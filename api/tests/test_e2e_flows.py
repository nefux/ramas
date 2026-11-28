"""
Pruebas E2E completas de Ramas + belo MCP + Agente IA.

Cubre:
1. Flujo end-to-end completo con una cuenta belo con fondos, depósitos, vaults,
   cotizaciones, interpretación + redondeo de sliders, simulación, activación,
   chat del agente, propuesta con guardrails, aprobación idempotente, rechazo,
   pausa, cron y errores 401/422 según contrato del frontend.
2. Flujo E2E en vivo reutilizable con CUALQUIER cuenta belo autorizada
   (funciona tanto con saldo $0 como con saldo real, sin mover fondos).

Ejecutar desde ramas-repo:
    python -m pytest api/tests/test_e2e_flows.py -v
    BELO_LIVE_TEST=1 LLM_LIVE_TEST=1 python -m pytest api/tests/test_e2e_flows.py -v
"""

from __future__ import annotations

import json
import os
import re
from datetime import timedelta
from typing import Any

import httpx
import jwt
import pytest

from api._ramas.belo_service import BeloService
from api._ramas.config import Settings
from api._ramas.engine import utc_now
from api._ramas.main import create_app, get_belo_service, get_settings, get_store
from api._ramas.store import InMemoryStore
from belo_mcp.client import TOKEN_FILE

TEST_JWT_SECRET = "e2e-test-jwt-secret-at-least-32-bytes"
TEST_CRON_SECRET = "e2e-cron-secret-123"
TEST_USER_ID = "99999999-9999-4999-8999-999999999999"

VALID_RULE_KINDS = {
    "save_pct",
    "save_fixed",
    "yield_idle",
    "convert_on_rate",
    "buy_on_rate",
    "buy_monthly",
    "save_goal",
}
VALID_HISTORY_STATUS = {"waiting", "done", "rejected", "expired", "plan"}
VALID_HISTORY_ICONS = {"guardar", "rend", "no", "espera", "plan", "pesos"}


@pytest.fixture
def anyio_backend() -> str:
    return "asyncio"


def _make_jwt(user_id: str = TEST_USER_ID) -> str:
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


def _mcp_ok(payload: dict[str, Any]) -> httpx.Response:
    return httpx.Response(
        200,
        json={
            "jsonrpc": "2.0",
            "id": 1,
            "result": {
                "structuredContent": payload,
                "content": [{"type": "text", "text": json.dumps(payload)}],
            },
        },
    )


def _assert_proposal_contract(prop: dict[str, Any]) -> None:
    lines = prop["lines"]
    assert isinstance(lines, list) and len(lines) >= 1
    assert any(l["main"] is True for l in lines)
    assert not prop["done_title"].endswith(".")
    assert re.match(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$", prop["expires_at"])
    reason = prop["reason"]
    assert len(reason) <= 220
    assert not reason.lower().startswith("¿por qué")
    assert "`" not in reason and "[" not in reason
    assert reason.count("**") % 2 == 0


def _assert_history_contract(items: list[dict[str, Any]]) -> None:
    for item in items:
        assert item["status"] in VALID_HISTORY_STATUS
        assert item["icon"] in VALID_HISTORY_ICONS
        assert isinstance(item["amount"], (int, float))
        assert item["amount"] >= 0
        assert "`" not in item["why"]
        assert item["why"].count("**") % 2 == 0


@pytest.mark.anyio
async def test_e2e_complete_user_journey_with_funded_belo_and_agent() -> None:
    """E2E integral de todos los contratos del frontend + OAuth belo + DeepSeek + Cron."""
    state: dict[str, Any] = {
        "argt": "2560000.00",  # US$2.000 a 1280
        "usdt": "400.00",
        "usdc": "100.00",      # US$500 en stablecoins
        "vault_usdt": "350.00",
        "price": "1280.00",
        "deposit_id": "dep-e2e-1",
        "swap_confirms": 0,
        "mcp_calls": [],
    }

    def mcp_handler(request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        if ".well-known/oauth-authorization-server" in url:
            return httpx.Response(200, json={
                "authorization_endpoint": "https://bifrost.belo.app/oauth/authorize",
                "token_endpoint": "https://bifrost.belo.app/oauth/token",
                "registration_endpoint": "https://bifrost.belo.app/oauth/register",
            })
        if "/oauth/register" in url:
            return httpx.Response(201, json={"client_id": "dyn_e2e_client"})
        if "/oauth/token" in url:
            return httpx.Response(200, json={
                "access_token": "belo-access-e2e",
                "refresh_token": "belo-refresh-e2e",
            })

        body = json.loads(request.content.decode("utf-8"))
        if body.get("method") != "tools/call":
            return httpx.Response(200, json={"jsonrpc": "2.0", "id": body.get("id"), "result": {}})

        name = body["params"]["name"]
        state["mcp_calls"].append(name)

        if name == "belo_get_balances":
            return _mcp_ok({
                "data": [
                    {
                        "currencyCode": "ARGt",
                        "available": state["argt"],
                        "yield": {"rate": "19.00%"},
                        "earned": {"total": "1200.00", "today": "50.00", "month": "400.00"},
                    },
                    {
                        "currencyCode": "USDT",
                        "available": state["usdt"],
                        "yield": {"rate": "3.32%", "extraYield": "6.68%", "totalYield": "10.00%"},
                        "earned": {"total": "12.50", "today": "0.10", "month": "2.50"},
                    },
                    {
                        "currencyCode": "USDC",
                        "available": state["usdc"],
                        "yield": {"rate": "2.32%"},
                        "earned": {"total": "1.20", "today": "0.01", "month": "0.20"},
                    },
                ]
            })
        if name == "belo_list_vaults":
            return _mcp_ok({
                "data": [{
                    "id": "vault-e2e-1",
                    "currencyCode": "USDT",
                    "balance": state["vault_usdt"],
                    "isYieldActive": True,
                    "rate": "10.00%",
                    "details": {"name": "Colchón USD", "icon": None, "cover": None, "description": None, "goalAmount": "3000.00"},
                }]
            })
        if name == "belo_list_transactions":
            return _mcp_ok({
                "data": [
                    {
                        "id": state["deposit_id"],
                        "type": "deposit",
                        "status": "success",
                        "amount": "1200.00",
                        "currency": "USDT",
                        "createdAt": "2026-11-28T10:00:00Z",
                        "updatedAt": "2026-11-28T10:00:01Z",
                        "metadata": None,
                    },
                    {
                        "id": "tx-out-e2e",
                        "type": "transfer",
                        "status": "success",
                        "amount": "300.00",
                        "currency": "USDT",
                        "createdAt": "2026-11-25T10:00:00Z",
                        "updatedAt": "2026-11-25T10:00:01Z",
                        "metadata": None,
                    },
                ]
            })
        if name == "belo_preview_swap":
            return _mcp_ok({
                "id": "quote-e2e-1",
                "status": "quoted",
                "pairCode": "USDT/ARGt",
                "type": "BUY",
                "price": state["price"],
                "baseAmount": "300.00",
                "quoteAmount": "384000.00",
                "expiresAt": "2026-11-28T23:00:00Z",
            })
        if name == "belo_confirm_swap":
            state["swap_confirms"] += 1
            state["argt"] = "2176000.00"  # -384.000 ARS (US$300 a 1280)
            state["usdt"] = "700.00"      # +300 USDT -> total USD 800
            return _mcp_ok({"id": "quote-e2e-1", "status": "pending", "approvalExpiresAt": None})
        if name == "belo_get_transaction":
            return _mcp_ok({
                "id": "quote-e2e-1",
                "type": "swap",
                "status": "success",
                "amount": "300.00",
                "currency": "USDT",
                "createdAt": "2026-11-28T10:05:00Z",
                "updatedAt": "2026-11-28T10:05:02Z",
                "metadata": None,
            })
        raise AssertionError(f"Tool inesperado: {name}")

    llm_calls = {"n": 0}

    def llm_handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content.decode("utf-8"))
        sys_prompt = body["messages"][0]["content"]
        has_tool_result = any(m.get("role") == "tool" for m in body["messages"])
        llm_calls["n"] += 1

        if not has_tool_result:
            return httpx.Response(200, json={
                "choices": [{
                    "message": {
                        "role": "assistant",
                        "content": "",
                        "tool_calls": [
                            {"id": "tc_bal", "type": "function", "function": {"name": "belo_get_balances", "arguments": "{}"}},
                            {"id": "tc_vlt", "type": "function", "function": {"name": "belo_list_vaults", "arguments": "{}"}},
                        ],
                    }
                }]
            })

        if "asistente financiero" in sys_prompt:
            return httpx.Response(200, json={
                "choices": [{
                    "message": {
                        "role": "assistant",
                        "content": "Tenés **US$2.000** en pesos (ARGt al 19%), **US$500** en dólares líquidos y **US$350** en tu bóveda Colchón USD.",
                    }
                }]
            })

        return httpx.Response(200, json={
            "choices": [{
                "message": {
                    "role": "assistant",
                    "content": json.dumps({
                        "decision": "propose",
                        "operation": "save_income",
                        "amount_usd": 999999,
                        "reason": "¿Por qué? - Cobraste **US$1.200** y tenés **$2.560.000** en ARGt `libre`.",
                        "message": "Preparé una propuesta de compra de **US$300** según tu meta.",
                    }),
                }
            }]
        })

    store = InMemoryStore()
    settings = Settings(
        supabase_url="https://example.supabase.co",
        supabase_service_role_key="service-role-test",
        supabase_jwt_secret=TEST_JWT_SECRET,
        deepseek_api_key="sk-e2e-agent",
        cron_secret=TEST_CRON_SECRET,
        belo_allow_local_token_file=False,
    )
    service = BeloService(
        settings=settings,
        store=store,
        transport=httpx.MockTransport(mcp_handler),
        llm_transport=httpx.MockTransport(llm_handler),
    )
    app = create_app()
    app.dependency_overrides[get_store] = lambda: store
    app.dependency_overrides[get_settings] = lambda: settings
    app.dependency_overrides[get_belo_service] = lambda: service

    headers = {"Authorization": f"Bearer {_make_jwt()}"}

    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app),
        base_url="http://testserver",
    ) as client:
        # 1) Health público + Auth requerido + Validación 422 según §3
        assert (await client.get("/api/health")).status_code == 200
        assert (await client.get("/api/account")).status_code == 401
        bad_val = await client.post("/api/plans/interpret", json={"text": ""}, headers=headers)
        assert bad_val.status_code == 422
        assert isinstance(bad_val.json()["detail"], str)

        # 2) OAuth Web PKCE completo (start -> callback)
        st0 = (await client.get("/api/belo/status", headers=headers)).json()
        assert st0 == {"connected": False, "mode": "demo", "belotag": None, "has_tokens": False, "token_source": "none"}

        oauth_start = await client.get("/api/belo/oauth/start", headers=headers)
        assert oauth_start.status_code == 200
        cb = await client.get(
            "/api/belo/oauth/callback",
            params={"code": "e2e-code", "state": oauth_start.json()["state"]},
        )
        # Vuelve a la app (pantalla /belo) en vez de una página suelta.
        assert cb.status_code == 303
        assert "/#/belo?estado=conectado" in cb.headers["location"]

        st1 = (await client.get("/api/belo/status", headers=headers)).json()
        assert st1["connected"] is True and st1["token_source"] == "user_db"

        # 3) Connect + Account + Profile reflejan saldos, vaults y movimientos reales de belo
        conn = await client.post("/api/belo/connect", json={"belotag": "@e2e"}, headers=headers)
        assert conn.status_code == 200
        acc = (await client.get("/api/account", headers=headers)).json()
        assert acc == {
            "pesos": 2000,
            "dolares": 500,
            "rendimiento": 350,
            "rate": 1280,
            "mode": "belo",
            "belotag": "@e2e",
            "username": None,  # cuenta anónima (no registrada)
        }
        prof = (await client.get("/api/profile", headers=headers)).json()
        assert prof["income"] == 1200
        assert prof["spend"] == 300

        # 4) Interpretar plan (§2.A: redondeo de sliders exacto; acá deterministic parser porque mock_llm no intercepta interpreter)
        plan_rule = {"kind": "save_goal", "value": 25, "limit": 500, "cushion": 200000, "goal": 3000}
        interp_ok = await client.post(
            "/api/plans/interpret",
            json={"text": "Guardar 23 % hasta juntar US$3.100"},
            headers=headers,
        )
        # Con deepseek_api_key="sk-e2e-agent", interpret falla en red simulada y cae cleanly a parse_plan_fallback!
        assert interp_ok.status_code == 200
        idata = interp_ok.json()
        assert idata["understood"] is True
        assert idata["rule"]["kind"] in VALID_RULE_KINDS
        assert idata["rule"] == plan_rule

        # 5) Simular (§2.E: 6 meses + 3 escenarios + hash) y Activar
        sim = await client.post("/api/plans/simulate", json={"rule": idata["rule"]}, headers=headers)
        assert sim.status_code == 200
        sdata = sim.json()
        assert len(sdata["months"]) == len(sdata["hecho"]) == len(sdata["con_plan"]) == 6
        assert len(sdata["scenarios"]) == 3
        act = await client.post(
            "/api/plans/activate",
            json={"rule": idata["rule"], "simulation_hash": sdata["simulation_hash"]},
            headers=headers,
        )
        assert act.status_code == 200
        assert (await client.get("/api/plans/active", headers=headers)).json()["plan"]["rule"] == plan_rule
        assert len((await client.get("/api/plans/past", headers=headers)).json()["past_plans"]) >= 1

        # Limpiar propuesta seed inicial
        await store.cancel_pending_proposals(TEST_USER_ID)

        # 6) Chat en vivo con el agente (POST /api/agent/ask)
        ask = await client.post(
            "/api/agent/ask",
            json={"question": "¿Cuánto tengo hoy en pesos, dólares y bóvedas?"},
            headers=headers,
        )
        assert ask.status_code == 200
        adata = ask.json()
        assert adata["agent_used"] is True
        assert [t["tool"] for t in adata["tools_used"]] == ["belo_get_balances", "belo_list_vaults"]
        assert "US$2.000" in adata["reply"]

        # 7) Análisis del agente / Sync crea Proposal validada por engine.py y sanitizada para RichNote
        an = await client.post("/api/agent/analyze", headers=headers)
        assert an.status_code == 200
        andata = an.json()
        assert andata["agent_used"] is True
        assert andata["decision"] == "propose"
        assert andata["proposals_created"] == 1
        prop = andata["proposal"]
        _assert_proposal_contract(prop)
        # 25% de US$1.200 = US$300 (jamás 999999 del LLM)
        assert prop["d_dolares"] == 300
        assert prop["d_pesos"] == -300
        assert "belo_confirm_swap" not in state["mcp_calls"]

        # 8) Aprobación con idempotency_key -> ejecuta swap en belo MCP y no duplica al reintentar
        prop_id = prop["id"]
        app1 = await client.post(
            f"/api/proposals/{prop_id}/approve",
            json={"idempotency_key": "e2e-idem-1"},
            headers=headers,
        )
        assert app1.status_code == 200
        assert app1.json()["status"] == "executed"
        assert app1.json()["account"]["dolares"] == 800
        assert app1.json()["account"]["pesos"] == 1700
        assert state["swap_confirms"] == 1

        app2 = await client.post(
            f"/api/proposals/{prop_id}/approve",
            json={"idempotency_key": "e2e-idem-1"},
            headers=headers,
        )
        assert app2.status_code == 200
        assert state["swap_confirms"] == 1

        # 9) Nuevo depósito -> Cron tick detecta y propone -> Usuario rechaza -> Cron vence otra expirada
        state["deposit_id"] = "dep-e2e-2"
        tick1 = await client.post(
            "/api/cron/agent-tick",
            headers={"Authorization": f"Bearer {TEST_CRON_SECRET}"},
        )
        assert tick1.status_code == 200
        assert tick1.json()["proposals_created"] == 1

        pending2 = (await client.get("/api/proposals?status=pending", headers=headers)).json()["proposals"]
        assert len(pending2) == 1
        rej = await client.post(f"/api/proposals/{pending2[0]['id']}/reject", json={}, headers=headers)
        assert rej.status_code == 200
        assert rej.json()["status"] == "rejected"

        # Pausar y reactivar plan
        assert (await client.post("/api/plans/active/pause", json={"paused": True}, headers=headers)).json()["plan"]["paused"] is True
        assert (await client.post("/api/plans/active/pause", json={"paused": False}, headers=headers)).json()["plan"]["paused"] is False

        # Validar contrato estricto de todo el historial generado (§2.D)
        hist = (await client.get("/api/history", headers=headers)).json()["items"]
        _assert_history_contract(hist)
        assert any("belo mcp" in h["tech"] for h in hist)
        assert any(h["status"] == "rejected" for h in hist)

        # 10) Desconectar vuelve limpio a demo
        disc = await client.post("/api/belo/disconnect", headers=headers)
        assert disc.status_code == 200 and disc.json() == {"status": "disconnected", "mode": "demo"}
        assert await store.get_belo_connection(TEST_USER_ID) is None


@pytest.mark.anyio
@pytest.mark.skipif(
    os.environ.get("BELO_LIVE_TEST") != "1" or not TOKEN_FILE.exists(),
    reason="Requiere BELO_LIVE_TEST=1 y tokens locales OAuth (~/.belo_mcp_tokens.json)",
)
async def test_e2e_live_any_belo_account() -> None:
    """
    Prueba E2E real agnóstica de cuenta: funciona con CUALQUIER cuenta belo
    autorizada (saldo $0 o con saldo real), sin ejecutar swaps irreversibles.
    """
    store = InMemoryStore()
    settings = Settings(
        supabase_url="https://example.supabase.co",
        supabase_service_role_key="service-role-test",
        supabase_jwt_secret=TEST_JWT_SECRET,
        deepseek_api_key=os.environ.get("DEEPSEEK_API_KEY", ""),
        belo_allow_local_token_file=True,
    )
    service = BeloService(settings=settings, store=store)
    app = create_app()
    app.dependency_overrides[get_store] = lambda: store
    app.dependency_overrides[get_settings] = lambda: settings
    app.dependency_overrides[get_belo_service] = lambda: service

    headers = {"Authorization": f"Bearer {_make_jwt('live-any-belo-user')}"}

    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app),
        base_url="http://testserver",
        timeout=35.0,
    ) as client:
        # 1) Plan completo (interpret -> simulate -> activate)
        interp = await client.post(
            "/api/plans/interpret",
            json={"text": "Guardar el 23 % de cada cobro hasta juntar 1800 dolares"},
            headers=headers,
        )
        assert interp.status_code == 200
        idata = interp.json()
        assert idata["understood"] is True
        rule = idata["rule"]
        assert rule["kind"] == "save_goal"
        assert rule["value"] % 5 == 0
        assert rule["goal"] % 250 == 0

        sim = await client.post("/api/plans/simulate", json={"rule": rule}, headers=headers)
        assert sim.status_code == 200
        sdata = sim.json()
        assert len(sdata["months"]) == len(sdata["hecho"]) == len(sdata["con_plan"]) == 6
        assert len(sdata["scenarios"]) == 3

        act = await client.post(
            "/api/plans/activate",
            json={"rule": rule, "simulation_hash": sdata["simulation_hash"]},
            headers=headers,
        )
        assert act.status_code == 200

        # 2) Conectar contra la cuenta real de belo que esté autorizada
        conn = await client.post("/api/belo/connect", json={}, headers=headers)
        assert conn.status_code == 200
        cdata = conn.json()
        assert cdata["status"] == "connected"
        assert cdata["account"]["mode"] == "belo"
        assert cdata["account"]["rate"] > 0
        assert cdata["account"]["pesos"] >= 0
        assert cdata["account"]["dolares"] >= 0
        assert cdata["account"]["rendimiento"] >= 0

        acc = await client.get("/api/account", headers=headers)
        assert acc.status_code == 200 and acc.json()["mode"] == "belo"

        prof = await client.get("/api/profile", headers=headers)
        assert prof.status_code == 200
        assert prof.json()["income"] >= 0 and prof.json()["spend"] >= 0

        # 3) Consulta en vivo al agente (si hay DEEPSEEK_API_KEY usa LLM + MCP; si no, resumen local con datos reales de belo)
        ask = await client.post(
            "/api/agent/ask",
            json={"question": "¿Cuánto saldo y qué tasas anuales tengo hoy en mi cuenta belo?"},
            headers=headers,
        )
        assert ask.status_code == 200
        ask_data = ask.json()
        assert len(ask_data["reply"]) > 10
        if os.environ.get("LLM_LIVE_TEST") == "1" and settings.has_deepseek:
            assert ask_data["agent_used"] is True
            assert len(ask_data["tools_used"]) >= 1

        # 4) Analyze seguro (solo propone o espera; nunca ejecuta swap)
        an = await client.post("/api/agent/analyze", headers=headers)
        assert an.status_code == 200
        andata = an.json()
        assert andata["decision"] in {"propose", "wait"}
        if andata["proposal"] is not None:
            _assert_proposal_contract(andata["proposal"])

        # 5) Historial y desconexión limpia
        hist = await client.get("/api/history", headers=headers)
        assert hist.status_code == 200
        _assert_history_contract(hist.json()["items"])

        disc = await client.post("/api/belo/disconnect", headers=headers)
        assert disc.status_code == 200 and disc.json()["mode"] == "demo"
