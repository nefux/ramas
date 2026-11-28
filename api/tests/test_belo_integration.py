"""
Tests de integración entre el backend FastAPI (`api/_ramas`) y `belo_mcp`.

Ejecutar desde ramas-repo:
    python -m pytest api/tests/test_belo_integration.py -v
    BELO_LIVE_TEST=1 python -m pytest api/tests/test_belo_integration.py -v
"""

from __future__ import annotations

import json
import os
from datetime import timedelta
from pathlib import Path
from typing import Any

import httpx
import jwt
import pytest

from api._ramas.belo_service import BeloService
from api._ramas.config import Settings, get_settings
from api._ramas.engine import utc_now
from api._ramas.main import create_app, get_belo_service, get_store
from api._ramas.store import InMemoryStore
from belo_mcp.client import TOKEN_FILE

TEST_JWT_SECRET = "super-secret-test-key-at-least-32-bytes-long"
TEST_USER_ID = "22222222-2222-4222-8222-222222222222"


@pytest.fixture
def anyio_backend() -> str:
    return "asyncio"


def _make_token(user_id: str = TEST_USER_ID) -> str:
    now = utc_now()
    return jwt.encode(
        {
            "sub": user_id,
            "iat": int(now.timestamp()),
            "exp": int((now + timedelta(hours=1)).timestamp()),
        },
        TEST_JWT_SECRET,
        algorithm="HS256",
    )


def _mcp_result(obj: dict[str, Any]) -> httpx.Response:
    return httpx.Response(
        200,
        json={
            "jsonrpc": "2.0",
            "id": 1,
            "result": {
                "structuredContent": obj,
                "content": [{"type": "text", "text": json.dumps(obj)}],
            },
        },
    )


def _build_belo_test_env(
    mcp_handler,
    *,
    with_env_tokens: bool = True,
) -> tuple[httpx.AsyncClient, InMemoryStore, dict[str, str]]:
    store = InMemoryStore()
    settings = Settings(
        supabase_url="https://example.supabase.co",
        supabase_service_role_key="service-role-test",
        supabase_jwt_secret=TEST_JWT_SECRET,
        belo_access_token="belo-acc-token" if with_env_tokens else "",
        belo_refresh_token="belo-ref-token" if with_env_tokens else "",
        belo_client_id="dyn_client",
    )
    service = BeloService(
        settings=settings,
        store=store,
        transport=httpx.MockTransport(mcp_handler),
    )
    app = create_app()
    app.dependency_overrides[get_store] = lambda: store
    app.dependency_overrides[get_settings] = lambda: settings
    app.dependency_overrides[get_belo_service] = lambda: service

    client = httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app),
        base_url="http://testserver",
    )
    headers = {"Authorization": f"Bearer {_make_token()}"}
    return client, store, headers


@pytest.mark.anyio
async def test_belo_connect_account_profile_and_disconnect() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content.decode("utf-8"))
        if body.get("method") != "tools/call":
            return httpx.Response(200, json={"jsonrpc": "2.0", "id": body.get("id"), "result": {}})
        name = body["params"]["name"]
        if name == "belo_get_balances":
            return _mcp_result({
                "data": [
                    {"currencyCode": "ARGt", "available": "1280000.00", "earned": {"total": "0", "today": "0", "month": "0"}},
                    {"currencyCode": "USDT", "available": "500.000000", "earned": {"total": "0", "today": "0", "month": "0"}},
                ]
            })
        if name == "belo_list_vaults":
            return _mcp_result({
                "data": [
                    {"id": "1", "currencyCode": "USDT", "balance": "150.00", "isYieldActive": True, "rate": "8.00%", "details": {"name": "Reserva", "icon": None, "cover": None, "description": None, "goalAmount": None}}
                ]
            })
        if name == "belo_preview_swap":
            return _mcp_result({"id": "q-rate", "status": "quoted", "pairCode": "USDT/ARGt", "type": "BUY", "price": "1280.00", "baseAmount": "1.00", "quoteAmount": "1280.00", "expiresAt": "2026-11-28T20:00:00Z"})
        if name == "belo_list_transactions":
            return _mcp_result({
                "data": [
                    {"id": "tx-dep-1", "type": "deposit", "status": "success", "amount": "1200.00", "currency": "USDT", "createdAt": "2026-11-01T10:00:00Z", "updatedAt": "2026-11-01T10:00:01Z", "metadata": None},
                    {"id": "tx-out-1", "type": "transfer", "status": "success", "amount": "200.00", "currency": "USDT", "createdAt": "2026-11-02T10:00:00Z", "updatedAt": "2026-11-02T10:00:01Z", "metadata": None},
                ]
            })
        raise AssertionError(f"Tool inesperado: {name}")

    client, _, headers = _build_belo_test_env(handler)
    async with client:
        st_before = (await client.get("/api/belo/status", headers=headers)).json()
        assert st_before["connected"] is False
        assert st_before["mode"] == "demo"
        assert st_before["token_source"] == "env"

        conn = await client.post("/api/belo/connect", json={"belotag": "@usuario"}, headers=headers)
        assert conn.status_code == 200
        cdata = conn.json()
        assert cdata["status"] == "connected"
        assert cdata["account"]["mode"] == "belo"
        assert cdata["account"]["belotag"] == "@usuario"
        assert cdata["account"]["pesos"] == 1000
        assert cdata["account"]["dolares"] == 500
        assert cdata["account"]["rendimiento"] == 150
        assert cdata["profile"]["income"] == 1200

        # GET /api/account y /api/profile ahora leen desde belo MCP
        acc = (await client.get("/api/account", headers=headers)).json()
        assert acc["mode"] == "belo"
        assert acc["pesos"] == 1000
        prof = (await client.get("/api/profile", headers=headers)).json()
        assert prof["income"] == 1200

        disc = (await client.post("/api/belo/disconnect", headers=headers)).json()
        assert disc == {"status": "disconnected", "mode": "demo"}


@pytest.mark.anyio
async def test_belo_sync_creates_proposal_and_approve_executes_real_swap() -> None:
    calls: list[str] = []
    state = {"price": "1280.00", "usdt": "500.000000", "argt": "1280000.00"}

    def handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content.decode("utf-8"))
        if body.get("method") != "tools/call":
            return httpx.Response(200, json={"jsonrpc": "2.0", "id": body.get("id"), "result": {}})
        name = body["params"]["name"]
        calls.append(name)
        if name == "belo_get_balances":
            return _mcp_result({
                "data": [
                    {"currencyCode": "ARGt", "available": state["argt"], "earned": {"total": "0", "today": "0", "month": "0"}},
                    {"currencyCode": "USDT", "available": state["usdt"], "earned": {"total": "0", "today": "0", "month": "0"}},
                ]
            })
        if name == "belo_list_vaults":
            return _mcp_result({"data": []})
        if name == "belo_list_transactions":
            return _mcp_result({
                "data": [
                    {"id": "dep-999", "type": "deposit", "status": "success", "amount": "1200.00", "currency": "USDT", "createdAt": "2026-11-28T12:00:00Z", "updatedAt": "2026-11-28T12:00:01Z", "metadata": None}
                ]
            })
        if name == "belo_preview_swap":
            return _mcp_result({
                "id": "swap-tx-1",
                "status": "quoted",
                "pairCode": "USDT/ARGt",
                "type": "BUY",
                "price": state["price"],
                "baseAmount": "360.00",
                "quoteAmount": "460800.00",
                "expiresAt": "2026-11-28T20:00:00Z",
            })
        if name == "belo_confirm_swap":
            state["usdt"] = "860.000000"
            state["argt"] = "819200.00"
            return _mcp_result({"id": "swap-tx-1", "status": "pending", "approvalExpiresAt": None})
        if name == "belo_get_transaction":
            return _mcp_result({"id": "swap-tx-1", "type": "swap", "status": "success", "amount": "360.00", "currency": "USDT", "createdAt": "2026-11-28T12:00:00Z", "updatedAt": "2026-11-28T12:00:05Z", "metadata": None})
        raise AssertionError(f"Tool inesperado: {name}")

    client, store, headers = _build_belo_test_env(handler)
    async with client:
        await client.post("/api/belo/connect", json={"belotag": "@nelson"}, headers=headers)
        # Limpiar propuesta seed inicial para probar sync real desde depósito en belo
        await store.cancel_pending_proposals(TEST_USER_ID)

        sync_resp = await client.post("/api/belo/sync", headers=headers)
        assert sync_resp.status_code == 200
        assert sync_resp.json()["proposals_created"] == 1

        pending = (await client.get("/api/proposals?status=pending", headers=headers)).json()["proposals"]
        assert len(pending) == 1
        prop_id = pending[0]["id"]

        # 1) Si el dólar saltó > 1 % al re-cotizar en belo, frena sin confirmar
        state["price"] = "1320.00"
        drift = await client.post(
            f"/api/proposals/{prop_id}/approve",
            json={"idempotency_key": "k-drift"},
            headers=headers,
        )
        assert drift.status_code == 409
        assert drift.json()["status"] == "cancelled_rate_changed"
        assert "belo_confirm_swap" not in calls
        rep_id = drift.json()["replacement_proposal_id"]

        # 2) Con precio estable, aprueba -> preview + confirm + polling -> executed
        ok = await client.post(
            f"/api/proposals/{rep_id}/approve",
            json={"idempotency_key": "k-ok"},
            headers=headers,
        )
        assert ok.status_code == 200
        assert ok.json()["status"] == "executed"
        assert ok.json()["account"]["dolares"] == 860
        assert "belo_confirm_swap" in calls
        assert "belo_get_transaction" in calls

        hist = (await client.get("/api/history", headers=headers)).json()["items"]
        assert any("belo mcp" in item["tech"] for item in hist)


@pytest.mark.anyio
async def test_belo_web_oauth_start_and_callback() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        if ".well-known/oauth-authorization-server" in url:
            return httpx.Response(200, json={
                "authorization_endpoint": "https://bifrost.belo.app/oauth/authorize",
                "token_endpoint": "https://bifrost.belo.app/oauth/token",
                "registration_endpoint": "https://bifrost.belo.app/oauth/register",
            })
        if "/oauth/register" in url:
            return httpx.Response(201, json={"client_id": "dyn_web_123"})
        if "/oauth/token" in url:
            return httpx.Response(200, json={
                "access_token": "web-access-xyz",
                "refresh_token": "web-refresh-xyz",
            })
        raise AssertionError(f"URL inesperada: {url}")

    client, store, headers = _build_belo_test_env(handler, with_env_tokens=False)
    async with client:
        start = await client.get("/api/belo/oauth/start", headers=headers)
        assert start.status_code == 200
        start_data = start.json()
        assert "bifrost.belo.app/oauth/authorize" in start_data["auth_url"]

        cb = await client.get(
            "/api/belo/oauth/callback",
            params={"code": "auth-code-1", "state": start_data["state"]},
        )
        assert cb.status_code == 303
        assert "/#/belo?estado=conectado" in cb.headers["location"]

        conn = await store.get_belo_connection(TEST_USER_ID)
        assert conn is not None
        assert conn["access_token"] == "web-access-xyz"
        assert conn["refresh_token"] == "web-refresh-xyz"
        acc = await store.get_account(TEST_USER_ID)
        assert acc["mode"] == "belo"


@pytest.mark.anyio
async def test_belo_auth_missing_awaiting_approval_and_readonly_vault() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content.decode("utf-8"))
        if body.get("method") != "tools/call":
            return httpx.Response(200, json={"jsonrpc": "2.0", "id": body.get("id"), "result": {}})
        name = body["params"]["name"]
        if name == "belo_get_balances":
            return _mcp_result({"data": [{"currencyCode": "USDT", "available": "500.00", "earned": {"total": "0", "today": "0", "month": "0"}}]})
        if name == "belo_list_vaults":
            return _mcp_result({"data": []})
        if name == "belo_list_transactions":
            return _mcp_result({"data": []})
        if name == "belo_preview_swap":
            return _mcp_result({"id": "swap-wait", "status": "quoted", "pairCode": "USDT/ARGt", "type": "BUY", "price": "1280.00", "baseAmount": "100.00", "quoteAmount": "128000.00", "expiresAt": "2026-11-28T20:00:00Z"})
        if name == "belo_confirm_swap":
            return _mcp_result({"id": "swap-wait", "status": "awaiting_approval", "approvalExpiresAt": "2026-11-28T20:05:00Z"})
        if name == "belo_get_transaction":
            return _mcp_result({"id": "swap-wait", "type": "swap", "status": "awaiting_approval", "amount": "100.00", "currency": "USDT", "createdAt": "2026-11-28T12:00:00Z", "updatedAt": "2026-11-28T12:00:01Z", "metadata": None})
        raise AssertionError(f"Tool inesperado: {name}")

    # 1) Sin tokens en headless devuelve 401 claro
    c_no_auth, _, h_no_auth = _build_belo_test_env(handler, with_env_tokens=False)
    async with c_no_auth:
        r = await c_no_auth.post("/api/belo/connect", json={}, headers=h_no_auth)
        assert r.status_code == 401

    # 2) awaiting_approval devuelve 409 manteniendo la propuesta pendiente y yield_idle devuelve 400
    c_ok, store, h_ok = _build_belo_test_env(handler, with_env_tokens=True)
    async with c_ok:
        await c_ok.post("/api/belo/connect", json={}, headers=h_ok)
        pending = (await c_ok.get("/api/proposals?status=pending", headers=h_ok)).json()["proposals"]
        prop_id = pending[0]["id"]

        # Probamos primero propuesta yield_idle (read-only en belo)
        rule = {"kind": "yield_idle", "value": 7, "limit": 500, "cushion": 200000, "goal": 0}
        sim = (await c_ok.post("/api/plans/simulate", json={"rule": rule}, headers=h_ok)).json()
        await c_ok.post("/api/plans/activate", json={"rule": rule, "simulation_hash": sim["simulation_hash"]}, headers=h_ok)
        await store.cancel_pending_proposals(TEST_USER_ID)
        # El simulador es solo de la cuenta de ejemplo (403 fuera de demo): para
        # generar la propuesta pasamos un momento a demo y volvemos a belo.
        await store.update_account(TEST_USER_ID, {"mode": "demo"})
        await c_ok.post("/api/events/tick", json={"days": 7}, headers=h_ok)
        await store.update_account(TEST_USER_ID, {"mode": "belo"})
        yield_props = (await c_ok.get("/api/proposals?status=pending", headers=h_ok)).json()["proposals"]
        assert len(yield_props) == 1
        y_res = await c_ok.post(f"/api/proposals/{yield_props[0]['id']}/approve", json={"idempotency_key": "y-1"}, headers=h_ok)
        assert y_res.status_code == 400
        assert "solo lectura" in y_res.json()["detail"].lower()

        # Probamos awaiting_approval con save_pct
        await store.cancel_pending_proposals(TEST_USER_ID)
        rule_save = {"kind": "save_pct", "value": 30, "limit": 500, "cushion": 200000, "goal": 0}
        sim_s = (await c_ok.post("/api/plans/simulate", json={"rule": rule_save}, headers=h_ok)).json()
        await c_ok.post("/api/plans/activate", json={"rule": rule_save, "simulation_hash": sim_s["simulation_hash"]}, headers=h_ok)
        await store.update_account(TEST_USER_ID, {"mode": "demo"})
        await c_ok.post("/api/events/income", json={"amount_usd": 1200}, headers=h_ok)
        await store.update_account(TEST_USER_ID, {"mode": "belo"})
        s_props = (await c_ok.get("/api/proposals?status=pending", headers=h_ok)).json()["proposals"]
        assert len(s_props) == 1

        # Acortamos sleep dentro del módulo belo_mcp.bridge para test rápido
        import belo_mcp.bridge as bridge_mod
        orig_sleep = bridge_mod.asyncio.sleep
        async def _no_sleep(_):
            return None
        bridge_mod.asyncio.sleep = _no_sleep
        try:
            wait_res = await c_ok.post(f"/api/proposals/{s_props[0]['id']}/approve", json={"idempotency_key": "w-1"}, headers=h_ok)
        finally:
            bridge_mod.asyncio.sleep = orig_sleep

        assert wait_res.status_code == 409
        assert wait_res.json()["status"] == "awaiting_approval"
        still_pending = (await c_ok.get("/api/proposals?status=pending", headers=h_ok)).json()["proposals"]
        assert len(still_pending) == 1


@pytest.mark.anyio
@pytest.mark.skipif(
    os.environ.get("BELO_LIVE_TEST") != "1" or not TOKEN_FILE.exists(),
    reason="Requiere BELO_LIVE_TEST=1 y tokens guardados en ~/.belo_mcp_tokens.json",
)
async def test_live_fastapi_connects_to_real_belo_mcp() -> None:
    """Prueba E2E real: FastAPI -> BeloService -> BeloRamasBridge -> belo MCP."""
    store = InMemoryStore()
    settings = Settings(
        supabase_url="https://example.supabase.co",
        supabase_service_role_key="service-role-test",
        supabase_jwt_secret=TEST_JWT_SECRET,
        belo_allow_local_token_file=True,
    )
    service = BeloService(settings=settings, store=store)
    app = create_app()
    app.dependency_overrides[get_store] = lambda: store
    app.dependency_overrides[get_settings] = lambda: settings
    app.dependency_overrides[get_belo_service] = lambda: service

    headers = {"Authorization": f"Bearer {_make_token()}"}
    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app),
        base_url="http://testserver",
    ) as client:
        conn = await client.post("/api/belo/connect", json={"belotag": "@demo"}, headers=headers)
        assert conn.status_code == 200
        assert conn.json()["account"]["mode"] == "belo"

        acc = await client.get("/api/account", headers=headers)
        assert acc.status_code == 200
        assert acc.json()["mode"] == "belo"
