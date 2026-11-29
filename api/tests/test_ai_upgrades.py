from __future__ import annotations

import json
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

TEST_JWT_SECRET = "upgrade-tests-jwt-secret-at-least-32-bytes"
TEST_USER_ID = "44444444-4444-4444-8444-444444444444"
VALID_ACTION_KINDS = {"simulate_rule", "interpret_plan", "open_goal", "open_belo", "navigate"}
VALID_NAV_PATHS = {"/planes", "/aprobar", "/historial", "/plan/nuevo"}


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


def _build_env(
    *,
    deepseek_api_key: str = "",
    llm_handler: Any = None,
) -> tuple[httpx.AsyncClient, InMemoryStore, dict[str, str]]:
    store = InMemoryStore()
    settings = Settings(
        supabase_url="https://example.supabase.co",
        supabase_service_role_key="service-role-test",
        supabase_jwt_secret=TEST_JWT_SECRET,
        deepseek_api_key=deepseek_api_key,
        belo_allow_local_token_file=False,
    )
    service = BeloService(
        settings=settings,
        store=store,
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


@pytest.mark.anyio
async def test_plans_interpret_ambiguous_context_and_colloquial_fallback() -> None:
    client, _, headers = _build_env()
    async with client:
        gib = await client.post("/api/plans/interpret", json={"text": "sas"}, headers=headers)
        assert gib.status_code == 200
        gdata = gib.json()
        assert gdata["understood"] is False
        assert gdata["rule"] is None
        assert gdata["reason"] == "ambiguous"
        assert gdata["ask"]
        assert 2 <= len(gdata["suggestions"]) <= 4

        vague = await client.post("/api/plans/interpret", json={"text": "quiero ahorrar"}, headers=headers)
        assert vague.status_code == 200
        vdata = vague.json()
        assert vdata["understood"] is False
        assert vdata["ask"]
        assert len(vdata["suggestions"]) >= 3

        # Multi-step clarification via context
        clarified = await client.post(
            "/api/plans/interpret",
            json={"text": "el 25% por cobro", "context": "quiero ahorrar"},
            headers=headers,
        )
        assert clarified.status_code == 200
        cdata = clarified.json()
        assert cdata["understood"] is True
        assert cdata["rule"]["kind"] == "save_pct"
        assert cdata["rule"]["value"] == 25

        goal_clarified = await client.post(
            "/api/plans/interpret",
            json={"text": "apartando el 25%", "context": "quiero juntar US$3.000"},
            headers=headers,
        )
        assert goal_clarified.status_code == 200
        gcdata = goal_clarified.json()
        assert gcdata["understood"] is True
        assert gcdata["rule"]["kind"] == "save_goal"
        assert gcdata["rule"]["value"] == 25
        assert gcdata["rule"]["goal"] == 3000

        colloquial = await client.post(
            "/api/plans/interpret",
            json={"text": "poner la plata parada a rendir"},
            headers=headers,
        )
        assert colloquial.status_code == 200
        assert colloquial.json()["understood"] is True
        assert colloquial.json()["rule"]["kind"] == "yield_idle"

        lucas = await client.post(
            "/api/plans/interpret",
            json={"text": "juntar 3 lucas verdes al 20%"},
            headers=headers,
        )
        assert lucas.status_code == 200
        assert lucas.json()["understood"] is True
        assert lucas.json()["rule"]["kind"] == "save_goal"
        assert lucas.json()["rule"]["goal"] == 3000


@pytest.mark.anyio
async def test_plans_interpret_deepseek_mock_warnings_and_suggestions(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    client, _, headers = _build_env(deepseek_api_key="sk-interpret-test")
    payloads = [
        {
            "understood": True,
            "rule": {"kind": "save_pct", "value": 20, "limit": 500, "cushion": 200000, "goal": 0},
            "warnings": ["Asumimos un 20 % conservador porque no aclaraste porcentaje."],
            "suggestions": ["Guardar el 30 % de cada cobro", "Guardar US$200 por cobro"],
        },
        {
            "understood": False,
            "rule": None,
            "reason": "ambiguous",
            "ask": "¿Qué porcentaje de tus cobros querés apartar?",
            "suggestions": ["Guardar el 20 % de cada cobro en dólares", "Poner a rendir lo que no use en 7 días"],
        },
    ]
    captured_user_msgs: list[str] = []

    class FakeResponse:
        def __init__(self, content: str) -> None:
            self._content = content

        def raise_for_status(self) -> None:
            return None

        def json(self) -> dict[str, Any]:
            return {"choices": [{"message": {"content": self._content}}]}

    class FakeAsyncClient:
        def __init__(self, *args: Any, **kwargs: Any) -> None:
            pass

        async def __aenter__(self) -> "FakeAsyncClient":
            return self

        async def __aexit__(self, *args: Any) -> None:
            return None

        async def post(self, *args: Any, **kwargs: Any) -> FakeResponse:
            msgs = kwargs["json"]["messages"]
            captured_user_msgs.append(msgs[-1]["content"])
            return FakeResponse(json.dumps(payloads.pop(0)))

    import api._ramas.interpreter as interpreter_mod

    monkeypatch.setattr(interpreter_mod.httpx, "AsyncClient", FakeAsyncClient)

    async with client:
        r1 = await client.post(
            "/api/plans/interpret",
            json={"text": "algo tranqui", "context": "quiero ahorrar cuando cobro"},
            headers=headers,
        )
        assert r1.status_code == 200
        d1 = r1.json()
        assert d1["understood"] is True
        assert d1["rule"]["kind"] == "save_pct"
        assert "Asumimos un 20 %" in d1["warnings"][0]
        assert len(d1["suggestions"]) == 2
        assert "quiero ahorrar cuando cobro" in captured_user_msgs[0]

        r2 = await client.post("/api/plans/interpret", json={"text": "sas"}, headers=headers)
        assert r2.status_code == 200
        d2 = r2.json()
        assert d2["understood"] is False
        assert d2["ask"]
        assert len(d2["suggestions"]) == 2


@pytest.mark.anyio
async def test_goals_interpret_fallback_clamping_feasibility_and_deepseek_mock(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    client, _, headers = _build_env()
    async with client:
        feasible = await client.post(
            "/api/goals/interpret",
            json={"text": "Viaje a Europa de US$3.000 en 10 meses"},
            headers=headers,
        )
        assert feasible.status_code == 200
        fdata = feasible.json()
        assert fdata["understood"] is True
        assert fdata["used_ai"] is False
        assert fdata["goal_label"] == "Viaje a Europa"
        assert fdata["amount_usd"] == 3000
        assert fdata["months"] == 10
        assert fdata["warning"] is None  # 300/mes <= spare (1200-840=360)
        assert len(fdata["options"]) == 3
        kinds = [o["rule"]["kind"] for o in fdata["options"]]
        assert kinds[0] == "save_goal"
        assert kinds[1] == "buy_monthly"
        assert kinds[2] in {"buy_on_rate", "save_pct"}

        infeasible = await client.post(
            "/api/goals/interpret",
            json={"text": "Juntar US$5.000 en 5 meses para un auto"},
            headers=headers,
        )
        assert infeasible.status_code == 200
        idata = infeasible.json()
        assert idata["warning"] is not None
        assert "libres" in idata["warning"].lower()

        clamped_hi = await client.post(
            "/api/goals/interpret",
            json={"text": "Juntar US$120000 en 1 mes"},
            headers=headers,
        )
        assert clamped_hi.status_code == 200
        assert clamped_hi.json()["amount_usd"] == 50000
        assert clamped_hi.json()["months"] == 3

        clamped_lo = await client.post(
            "/api/goals/interpret",
            json={"text": "Juntar US$50 en 2 meses"},
            headers=headers,
        )
        assert clamped_lo.status_code == 200
        assert clamped_lo.json()["amount_usd"] == 250
        assert clamped_lo.json()["months"] == 3

        unclear = await client.post(
            "/api/goals/interpret",
            json={"text": "sas"},
            headers=headers,
        )
        assert unclear.status_code == 200
        assert unclear.json()["understood"] is False
        assert unclear.json()["ask"]

    # DeepSeek mock with out-of-range numbers to verify Python clamping
    c_ai, _, h_ai = _build_env(deepseek_api_key="sk-goal-test")

    class FakeGoalResp:
        def raise_for_status(self) -> None:
            return None

        def json(self) -> dict[str, Any]:
            return {
                "choices": [{
                    "message": {
                        "content": json.dumps({
                            "understood": True,
                            "goal_label": "Fondo de emergencia",
                            "amount_usd": 999999,
                            "months": 99,
                            "summary": "Plan de respaldo en dólares.",
                            "ask": None,
                            "third_kind": "buy_on_rate",
                        })
                    }
                }]
            }

    class FakeGoalClient:
        def __init__(self, *args: Any, **kwargs: Any) -> None:
            pass

        async def __aenter__(self) -> "FakeGoalClient":
            return self

        async def __aexit__(self, *args: Any) -> None:
            return None

        async def post(self, *args: Any, **kwargs: Any) -> FakeGoalResp:
            return FakeGoalResp()

    import api._ramas.interpreter as interpreter_mod

    monkeypatch.setattr(interpreter_mod.httpx, "AsyncClient", FakeGoalClient)

    async with c_ai:
        r_ai = await c_ai.post(
            "/api/goals/interpret",
            json={"text": "Quiero un fondo de emergencia grande"},
            headers=h_ai,
        )
        assert r_ai.status_code == 200
        ai_data = r_ai.json()
        assert ai_data["used_ai"] is True
        assert ai_data["goal_label"] == "Fondo de emergencia"
        assert ai_data["amount_usd"] == 50000
        assert ai_data["months"] == 36
        assert ai_data["warning"] is not None  # ceil(50000/36)=1389 > spare 360
        assert len(ai_data["options"]) == 3


@pytest.mark.anyio
async def test_agent_ask_demo_mode_app_help_and_simulated_belo() -> None:
    client, store, headers = _build_env()
    async with client:
        # 1) App help question in demo mode (no Belo OAuth)
        help_res = await client.post(
            "/api/agent/ask",
            json={"question": "¿Cómo funciona Ramas?", "screen_context": "/planes"},
            headers=headers,
        )
        assert help_res.status_code == 200
        hdata = help_res.json()
        assert hdata["mode"] == "demo"
        assert hdata["agent_used"] is False
        assert "nada se mueve sin tu ok" in hdata["reply"].lower()
        assert len(hdata["actions"]) >= 1
        assert len(hdata["suggestions"]) >= 2
        for act in hdata["actions"]:
            assert act["kind"] in VALID_ACTION_KINDS
            if act["kind"] == "navigate":
                assert act["payload"]["path"] in VALID_NAV_PATHS

        # 2) Simulated Belo vaults question
        vaults_res = await client.post(
            "/api/agent/ask",
            json={"question": "¿Qué bóvedas y tasas tengo hoy?"},
            headers=headers,
        )
        assert vaults_res.status_code == 200
        vdata = vaults_res.json()
        assert vdata["mode"] == "demo"
        assert "Fondo de emergencia" in vdata["reply"]
        assert any(t["tool"] == "belo_list_vaults" for t in vdata["tools_used"])

        # 3) Simulated Belo transactions question
        tx_res = await client.post(
            "/api/agent/ask",
            json={"question": "Mostrame mis últimos movimientos"},
            headers=headers,
        )
        assert tx_res.status_code == 200
        tdata = tx_res.json()
        assert any(t["tool"] == "belo_list_transactions" for t in tdata["tools_used"])
        assert "belo" in tdata["reply"].lower()

        # 4) Live mode without Belo connected should not raise 401 and should suggest open_belo
        reg_uid = "55555555-5555-4555-8555-555555555555"
        store.create_registered_account(reg_uid, "sofia_live")
        live_headers = {"Authorization": f"Bearer {_make_token(reg_uid)}"}
        live_res = await client.post(
            "/api/agent/ask",
            json={"question": "¿Cuál es mi saldo?"},
            headers=live_headers,
        )
        assert live_res.status_code == 200
        ldata = live_res.json()
        assert ldata["mode"] == "live"
        assert "Fondo de emergencia" not in ldata["reply"]
        assert any(a["kind"] == "open_belo" for a in ldata["actions"])


@pytest.mark.anyio
async def test_agent_ask_multiturn_history_and_analyze_in_demo_mode() -> None:
    captured_messages: list[list[dict[str, Any]]] = []
    turn = {"n": 0}

    def llm_handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content.decode("utf-8"))
        messages = body["messages"]
        captured_messages.append(messages)
        sys_prompt = messages[0]["content"]
        has_tool_result = any(m.get("role") == "tool" for m in messages)
        turn["n"] += 1

        if "asistente financiero" in sys_prompt:
            if not has_tool_result:
                return httpx.Response(200, json={
                    "choices": [{
                        "message": {
                            "role": "assistant",
                            "content": "",
                            "tool_calls": [{
                                "id": "tc_sim_1",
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
                        "content": "En tu cuenta demo simulada tenés **US$1.250** en Fondo de emergencia (10 % TNA) y **US$871,40** en USDT.",
                    }
                }]
            })

        # analyze branch
        if not has_tool_result:
            return httpx.Response(200, json={
                "choices": [{
                    "message": {
                        "role": "assistant",
                        "content": "",
                        "tool_calls": [{
                            "id": "tc_an_1",
                            "type": "function",
                            "function": {"name": "belo_get_balances", "arguments": "{}"},
                        }],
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
                        "amount_usd": 486,
                        "reason": "Detectamos un cobro reciente en tu demo simulado de belo y tenés margen en pesos.",
                        "message": "Preparé una propuesta según tu plan activo.",
                    }),
                }
            }]
        })

    client, store, headers = _build_env(deepseek_api_key="sk-demo-agent", llm_handler=llm_handler)
    async with client:
        ask_res = await client.post(
            "/api/agent/ask",
            json={
                "question": "¿Y cuánto rinden esas bóvedas?",
                "screen_context": "/planes",
                "history": [
                    {"role": "user", "content": "Hola, quiero ver mis ahorros"},
                    {"role": "assistant", "content": "¡Hola! Podés revisar tus bóvedas y saldo en demo."},
                ],
            },
            headers=headers,
        )
        assert ask_res.status_code == 200
        adata = ask_res.json()
        assert adata["agent_used"] is True
        assert adata["mode"] == "demo"
        assert adata["tools_used"][0]["tool"] == "belo_list_vaults"
        assert "Fondo de emergencia" in adata["reply"]
        assert len(adata["actions"]) >= 1
        assert len(adata["suggestions"]) >= 2

        # Verify multi-turn history and data_source were sent to DeepSeek
        first_call_msgs = captured_messages[0]
        assert "simulada" in first_call_msgs[-1]["content"].lower()
        assert any(m["role"] == "user" and "quiero ver mis ahorros" in m["content"] for m in first_call_msgs)
        assert any(m["role"] == "assistant" and "revisar tus bóvedas" in m["content"] for m in first_call_msgs)

        # Analyze in demo mode: initially waits because seeded demo has 1 pending proposal
        an_wait = await client.post("/api/agent/analyze", headers=headers)
        assert an_wait.status_code == 200
        assert an_wait.json()["decision"] == "wait"
        assert an_wait.json()["proposals_created"] == 0

        # Clear pending proposal -> analyze proposes based on SimulatedBeloMCPClient deposit + engine guardrail
        await store.cancel_pending_proposals(TEST_USER_ID)
        an_prop = await client.post("/api/agent/analyze", headers=headers)
        assert an_prop.status_code == 200
        pdata = an_prop.json()
        assert pdata["agent_used"] is True
        assert pdata["decision"] == "propose"
        assert pdata["proposals_created"] == 1
        assert pdata["proposal"] is not None
        # 30 % de 1620 = 486, acotado al límite de 500 y colchón de demo
        main_amt = next(l["amount"] for l in pdata["proposal"]["lines"] if l["main"])
        assert main_amt == 486


@pytest.mark.anyio
async def test_agent_ask_compact_demo_payload_clean_markdown_and_starter_actions() -> None:
    tool_outputs: list[dict[str, Any]] = []

    def llm_handler(request: httpx.Request) -> httpx.Response:
        req = json.loads(request.content.decode("utf-8"))
        msgs = req["messages"]
        for m in msgs:
            if m.get("role") == "tool":
                tool_outputs.append(json.loads(m["content"]))
        if not any(m.get("role") == "tool" for m in msgs):
            return httpx.Response(200, json={
                "choices": [{
                    "message": {
                        "role": "assistant",
                        "content": "",
                        "tool_calls": [{
                            "id": "tc_tx_compact",
                            "type": "function",
                            "function": {"name": "belo_list_transactions", "arguments": '{"limit": 50}'},
                        }],
                    }
                }]
            })
        return httpx.Response(200, json={
            "choices": [{
                "message": {
                    "role": "assistant",
                    "content": 'Tenés **US$0,03** y tu plan *"Guardar el 20 %"* ya está listo.',
                }
            }]
        })

    client, _, headers = _build_env(deepseek_api_key="sk-compact-test", llm_handler=llm_handler)
    async with client:
        res = await client.post(
            "/api/agent/ask",
            json={"question": "¿Seré millonario con mis 0.03 USDT?"},
            headers=headers,
        )
        assert res.status_code == 200
        body = res.json()
        # *...* simples se limpian mientras **...** se conserva.
        assert "*\"" not in body["reply"]
        assert '"Guardar el 20 %"' in body["reply"]
        assert "**US$0,03**" in body["reply"]
        # Las preguntas de inicio / crecimiento devuelven acciones concretas de simulación / objetivo.
        kinds = {a["kind"] for a in body["actions"]}
        assert "simulate_rule" in kinds or "open_goal" in kinds
        # El payload de transacciones al LLM se compacta a <= 15 ítems sin receipt/approval pesados.
        assert len(tool_outputs) == 1
        txs = tool_outputs[0]["data"]
        assert len(txs) <= 15
        assert "receipt" not in txs[0]
        assert "approval" not in txs[0]
