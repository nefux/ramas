"""
Tests del Agente IA (tool-calling DeepSeek + belo_mcp + cron + chat).

Ejecutar desde ramas-repo:
    python -m pytest api/tests/test_agent_belo.py -v
    BELO_LIVE_TEST=1 LLM_LIVE_TEST=1 python -m pytest api/tests/test_agent_belo.py -v
"""

from __future__ import annotations

import json
import os
from datetime import timedelta
from typing import Any

import httpx
import jwt
import pytest

from api._ramas.agent import BeloAgent, _execute_safe_tool
from api._ramas.belo_service import BeloService
from api._ramas.config import Settings, get_settings
from api._ramas.engine import utc_now
from api._ramas.main import create_app, get_belo_service, get_store
from api._ramas.schemas import PlanRule, Proposal, ProposalLine, RuleKind
from api._ramas.store import InMemoryStore
from belo_mcp.client import BeloMCPClient, TOKEN_FILE

TEST_JWT_SECRET = "super-secret-test-key-at-least-32-bytes-long"
TEST_USER_ID = "33333333-3333-4333-8333-333333333333"
TEST_CRON_SECRET = "cron-secret-for-tests-123"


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


def _build_agent_env(
    mcp_handler,
    llm_handler,
    *,
    deepseek_api_key: str = "sk-agent-test",
    cron_secret: str = TEST_CRON_SECRET,
) -> tuple[httpx.AsyncClient, InMemoryStore, dict[str, str]]:
    store = InMemoryStore()
    settings = Settings(
        supabase_url="https://example.supabase.co",
        supabase_service_role_key="service-role-test",
        supabase_jwt_secret=TEST_JWT_SECRET,
        deepseek_api_key=deepseek_api_key,
        belo_access_token="belo-acc",
        belo_refresh_token="belo-ref",
        belo_client_id="dyn_test",
        cron_secret=cron_secret,
    )
    service = BeloService(
        settings=settings,
        store=store,
        transport=httpx.MockTransport(mcp_handler),
        llm_transport=httpx.MockTransport(llm_handler) if llm_handler else None,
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


async def _as_belo_account(store: InMemoryStore, user_id: str = TEST_USER_ID) -> None:
    await store.ensure_seeded(user_id)
    await store.update_account(user_id, {"mode": "belo"})


@pytest.mark.anyio
async def test_agent_whitelist_blocks_confirm_swap() -> None:
    mcp_client = BeloMCPClient(token_file=None, headless=True)
    raw, trace = await _execute_safe_tool(mcp_client, "belo_confirm_swap", {"transactionId": "abc"})
    assert trace["ok"] is False
    assert "no permitida" in raw.lower()


@pytest.mark.anyio
async def test_agent_analyze_tool_calling_and_deterministic_guardrail() -> None:
    mcp_calls: list[str] = []

    def mcp_handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content.decode("utf-8"))
        if body.get("method") != "tools/call":
            return httpx.Response(200, json={"jsonrpc": "2.0", "id": body.get("id"), "result": {}})
        name = body["params"]["name"]
        mcp_calls.append(name)
        if name == "belo_get_balances":
            return _mcp_result({
                "data": [
                    {"currencyCode": "ARGt", "available": "1280000.00", "earned": {"total": "0", "today": "0", "month": "0"}},
                    {"currencyCode": "USDT", "available": "200.00", "earned": {"total": "0", "today": "0", "month": "0"}},
                ]
            })
        if name == "belo_list_vaults":
            return _mcp_result({"data": []})
        if name == "belo_preview_swap":
            return _mcp_result({
                "id": "q-1",
                "status": "quoted",
                "pairCode": "USDT/ARGt",
                "type": "BUY",
                "price": "1280.00",
                "baseAmount": "1.00",
                "quoteAmount": "1280.00",
                "expiresAt": "2026-11-28T20:00:00Z",
            })
        if name == "belo_list_transactions":
            return _mcp_result({
                "data": [
                    {
                        "id": "dep-777",
                        "type": "deposit",
                        "status": "success",
                        "amount": "1200.00",
                        "currency": "USDT",
                        "createdAt": "2026-11-28T10:00:00Z",
                        "updatedAt": "2026-11-28T10:00:01Z",
                        "metadata": None,
                    }
                ]
            })
        raise AssertionError(f"Tool inesperado: {name}")

    llm_turn = {"n": 0}

    def llm_handler(request: httpx.Request) -> httpx.Response:
        llm_turn["n"] += 1
        if llm_turn["n"] == 1:
            # El LLM pide primero consultar balances en vivo
            return httpx.Response(200, json={
                "choices": [{
                    "message": {
                        "role": "assistant",
                        "content": "",
                        "tool_calls": [{
                            "id": "tc_1",
                            "type": "function",
                            "function": {"name": "belo_get_balances", "arguments": "{}"},
                        }],
                    }
                }]
            })
        # Luego sugiere un monto inflado adrede (99999); Python debe acotar con limit/plan!
        return httpx.Response(200, json={
            "choices": [{
                "message": {
                    "role": "assistant",
                    "content": json.dumps({
                        "decision": "propose",
                        "operation": "save_income",
                        "amount_usd": 99999,
                        "reason": "¿Por qué? - Detecté tu depósito de **US$1.200** y tenés colchón suficiente en `ARGt` **sin cerrar",
                        "message": "El agente analizó belo y preparó una propuesta.",
                    }),
                }
            }]
        })

    client, store, headers = _build_agent_env(mcp_handler, llm_handler)
    async with client:
        await client.post("/api/belo/connect", json={"belotag": "@nelson"}, headers=headers)
        await store.cancel_pending_proposals(TEST_USER_ID)

        resp = await client.post("/api/agent/analyze", headers=headers)
        assert resp.status_code == 200
        data = resp.json()
        assert data["agent_used"] is True
        assert data["decision"] == "propose"
        assert data["proposals_created"] == 1
        assert [t["tool"] for t in data["tools_used"]] == ["belo_get_balances"]
        # Guardrail financiero: el 30 % de 1200 es 360 (NO 99999) y conserva el reason sanitizado para RichNote
        prop_amt = next(l["amount"] for l in data["proposal"]["lines"] if l["main"])
        assert prop_amt == 360
        reason = data["proposal"]["reason"]
        assert "colchón suficiente" in reason
        assert not reason.lower().startswith("¿por qué")
        assert "`" not in reason
        assert reason.count("**") % 2 == 0
        assert "belo_confirm_swap" not in mcp_calls


@pytest.mark.anyio
async def test_agent_ask_with_tool_calling_and_offline_fallback() -> None:
    def mcp_handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content.decode("utf-8"))
        if body.get("method") != "tools/call":
            return httpx.Response(200, json={"jsonrpc": "2.0", "id": body.get("id"), "result": {}})
        name = body["params"]["name"]
        if name == "belo_get_balances":
            return _mcp_result({"data": [{"currencyCode": "USDT", "available": "420.00", "earned": {"total": "1.20", "today": "0.05", "month": "0.50"}}]})
        if name == "belo_list_vaults":
            return _mcp_result({"data": [{"id": "5", "currencyCode": "ARS", "balance": "50000.00", "isYieldActive": True, "rate": "35.00%", "details": {"name": "Reserva", "icon": None, "cover": None, "description": None, "goalAmount": None}}]})
        if name == "belo_preview_swap":
            return _mcp_result({"id": "q-1", "status": "quoted", "pairCode": "USDT/ARGt", "type": "BUY", "price": "1280.00", "baseAmount": "1.00", "quoteAmount": "1280.00", "expiresAt": "2026-11-28T20:00:00Z"})
        if name == "belo_list_transactions":
            return _mcp_result({"data": []})
        raise AssertionError(f"Tool inesperado: {name}")

    turn = {"n": 0}

    def llm_handler(request: httpx.Request) -> httpx.Response:
        turn["n"] += 1
        if turn["n"] == 1:
            return httpx.Response(200, json={
                "choices": [{
                    "message": {
                        "role": "assistant",
                        "content": "",
                        "tool_calls": [{
                            "id": "tc_v",
                            "type": "function",
                            "function": {"name": "belo_list_vaults", "arguments": "{}"},
                        }],
                    }
                }]
            })
        return httpx.Response(200, json={
            "choices": [{
                "message": {
                    "role": "assistant",
                    "content": "Tenés US$420 en USDT y una bóveda 'Reserva' rindiendo 35 % anual.",
                }
            }]
        })

    c_ai, store_ai, headers = _build_agent_env(mcp_handler, llm_handler)
    await _as_belo_account(store_ai)
    async with c_ai:
        res = await c_ai.post("/api/agent/ask", json={"question": "¿Qué tengo en vaults y USDT?"}, headers=headers)
        assert res.status_code == 200
        body = res.json()
        assert body["agent_used"] is True
        assert "Reserva" in body["reply"]
        assert body["tools_used"][0]["tool"] == "belo_list_vaults"

    # Sin API key de DeepSeek devuelve respuesta real armada desde belo sin fallar
    c_off, store_off, headers_off = _build_agent_env(mcp_handler, None, deepseek_api_key="")
    await _as_belo_account(store_off)
    async with c_off:
        res_off = await c_off.post("/api/agent/ask", json={"question": "¿Cuál es mi saldo?"}, headers=headers_off)
        assert res_off.status_code == 200
        assert res_off.json()["agent_used"] is False
        assert "420" in res_off.json()["reply"]

    # Error HTTP 401 de DeepSeek informa causa segura sin exponer API key
    def llm_401(request: httpx.Request) -> httpx.Response:
        return httpx.Response(401, json={"error": {"message": "Invalid API key sk-secret123"}})

    c_401, store_401, headers_401 = _build_agent_env(mcp_handler, llm_401)
    await _as_belo_account(store_401)
    async with c_401:
        res_401 = await c_401.post("/api/agent/ask", json={"question": "Hola"}, headers=headers_401)
        assert res_401.status_code == 200
        r401 = res_401.json()
        assert r401["agent_used"] is False
        assert "HTTP 401" in r401["reply"]
        assert "sk-secret123" not in r401["reply"]
        # "Hola" ya no vuelca saldos: saluda y cuenta qué puede hacer.
        assert "Soy tu asistente" in r401["reply"]

    # Timeout de DeepSeek informa timeout en español
    def llm_timeout(request: httpx.Request) -> httpx.Response:
        raise httpx.ReadTimeout("timed out", request=request)

    c_to, store_to, headers_to = _build_agent_env(mcp_handler, llm_timeout)
    await _as_belo_account(store_to)
    async with c_to:
        res_to = await c_to.post("/api/agent/ask", json={"question": "Hola"}, headers=headers_to)
        assert res_to.status_code == 200
        assert "timeout" in res_to.json()["reply"].lower()


@pytest.mark.anyio
async def test_cron_agent_tick_security_expiry_and_sync() -> None:
    def mcp_handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content.decode("utf-8"))
        if body.get("method") != "tools/call":
            return httpx.Response(200, json={"jsonrpc": "2.0", "id": body.get("id"), "result": {}})
        name = body["params"]["name"]
        if name == "belo_get_balances":
            return _mcp_result({"data": [{"currencyCode": "ARGt", "available": "1280000.00", "earned": {"total": "0", "today": "0", "month": "0"}}]})
        if name == "belo_list_vaults":
            return _mcp_result({"data": []})
        if name == "belo_preview_swap":
            return _mcp_result({"id": "q-c", "status": "quoted", "pairCode": "USDT/ARGt", "type": "BUY", "price": "1280.00", "baseAmount": "1.00", "quoteAmount": "1280.00", "expiresAt": "2026-11-28T20:00:00Z"})
        if name == "belo_list_transactions":
            return _mcp_result({"data": [{"id": "dep-cron-1", "type": "deposit", "status": "success", "amount": "1200.00", "currency": "USDT", "createdAt": "2026-11-28T11:00:00Z", "updatedAt": "2026-11-28T11:00:01Z", "metadata": None}]})
        raise AssertionError(f"Tool inesperado: {name}")

    client, store, headers = _build_agent_env(mcp_handler, None, deepseek_api_key="")
    async with client:
        # 1) Sin CRON_SECRET devuelve 401
        bad = await client.post("/api/cron/agent-tick")
        assert bad.status_code == 401

        # 2) Conectamos usuario y forzamos expiración de su propuesta seed
        await client.post("/api/belo/connect", json={}, headers=headers)
        for p in store.proposals[TEST_USER_ID]:
            if p["status"] == "pending":
                p["expires_at"] = (utc_now() - timedelta(minutes=5)).isoformat()

        # 3) Cron (soporta GET como Vercel Cron y POST) vence la vieja y crea nueva desde depósito
        tick = await client.get(
            "/api/cron/agent-tick",
            headers={"Authorization": f"Bearer {TEST_CRON_SECRET}"},
        )
        assert tick.status_code == 200
        tdata = tick.json()
        assert tdata["ok"] is True
        assert tdata["users_checked"] == 1
        assert tdata["proposals_expired"] == 1
        assert tdata["proposals_created"] == 1
        assert tdata["errors"] == 0


@pytest.mark.anyio
@pytest.mark.skipif(
    os.environ.get("BELO_LIVE_TEST") != "1"
    or os.environ.get("LLM_LIVE_TEST") != "1"
    or not TOKEN_FILE.exists()
    or not os.environ.get("DEEPSEEK_API_KEY"),
    reason="Requiere BELO_LIVE_TEST=1, LLM_LIVE_TEST=1, ~/.belo_mcp_tokens.json y DEEPSEEK_API_KEY",
)
async def test_live_agent_ask_and_analyze_with_real_deepseek_and_belo() -> None:
    """Prueba E2E real: FastAPI -> BeloAgent (DeepSeek real) -> belo MCP real (solo lectura)."""
    store = InMemoryStore()
    settings = Settings(
        supabase_url="https://example.supabase.co",
        supabase_service_role_key="service-role-test",
        supabase_jwt_secret=TEST_JWT_SECRET,
        deepseek_api_key=os.environ["DEEPSEEK_API_KEY"],
        deepseek_model=os.getenv("DEEPSEEK_MODEL", "deepseek-flash"),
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
        await client.post("/api/belo/connect", json={}, headers=headers)
        ask = await client.post(
            "/api/agent/ask",
            json={"question": "¿Cuánto rendimiento anual tiene USDT en mi cuenta belo según los datos reales?"},
            headers=headers,
        )
        assert ask.status_code == 200
        adata = ask.json()
        assert adata["agent_used"] is True
        assert len(adata["tools_used"]) >= 1
        assert adata["reply"]


@pytest.mark.anyio
async def test_agent_ask_demo_account_never_touches_belo() -> None:
    """Cuenta demo + tokens BELO_* en el entorno: responde con datos simulados sin llamar a Belo."""
    calls = {"n": 0}

    def mcp_handler(request: httpx.Request) -> httpx.Response:
        calls["n"] += 1
        raise AssertionError(f"No debería llamar a Belo en modo demo: {request.url}")

    client, store, headers = _build_agent_env(mcp_handler, None, deepseek_api_key="")
    async with client:
        res = await client.post("/api/agent/ask", json={"question": "¿Cuál es mi saldo?"}, headers=headers)
        assert res.status_code == 200, res.text
        body = res.json()
        assert body["mode"] == "demo"
        assert "simulada" in body["reply"].lower()
    assert calls["n"] == 0


@pytest.mark.anyio
async def test_agent_ask_belo_auth_expired_falls_back_without_401() -> None:
    """Cuenta belo con token vencido: el chat responde 200 sin Belo y sugiere reconectar."""

    def mcp_handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(401, json={"error": "invalid_token"})

    client, store, headers = _build_agent_env(mcp_handler, None, deepseek_api_key="")
    await _as_belo_account(store)
    async with client:
        res = await client.post("/api/agent/ask", json={"question": "¿Cuál es mi saldo?"}, headers=headers)
        assert res.status_code == 200, res.text
        body = res.json()
        assert body["mode"] == "belo"
        assert body["reply"]
        assert body["suggestions"][0] == "Reconectá tu cuenta belo"
