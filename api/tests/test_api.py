from __future__ import annotations

from datetime import timedelta
from typing import Any

import httpx
import jwt
import pytest

from api._ramas.config import Settings, get_settings
from api._ramas.engine import utc_now
from api._ramas.main import create_app, get_store
from api._ramas.schemas import PlanRule, RuleKind
from api._ramas.store import InMemoryStore

TEST_JWT_SECRET = "super-secret-test-key-at-least-32-bytes-long"
TEST_USER_ID = "11111111-1111-4111-8111-111111111111"


def _make_token(user_id: str = TEST_USER_ID, exp_delta_seconds: int = 3600) -> str:
    now = utc_now()
    payload = {
        "sub": user_id,
        "iat": int(now.timestamp()),
        "exp": int((now + timedelta(seconds=exp_delta_seconds)).timestamp()),
    }
    return jwt.encode(payload, TEST_JWT_SECRET, algorithm="HS256")


def _build_env(deepseek_api_key: str = "") -> tuple[httpx.AsyncClient, InMemoryStore, dict[str, str]]:
    store = InMemoryStore()
    settings = Settings(
        supabase_url="https://example.supabase.co",
        supabase_service_role_key="service-role-test",
        supabase_jwt_secret=TEST_JWT_SECRET,
        deepseek_api_key=deepseek_api_key,
    )
    app = create_app()
    app.dependency_overrides[get_store] = lambda: store
    app.dependency_overrides[get_settings] = lambda: settings
    client = httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app),
        base_url="http://testserver",
    )
    headers = {"Authorization": f"Bearer {_make_token()}"}
    return client, store, headers


@pytest.mark.anyio
async def test_health_no_auth() -> None:
    client, _, _ = _build_env()
    async with client:
        resp = await client.get("/api/health")
    assert resp.status_code == 200
    assert resp.json() == {"ok": True, "version": "0.1.0", "mode": "demo"}


@pytest.mark.anyio
async def test_auth_required_and_invalid() -> None:
    client, _, _ = _build_env()
    async with client:
        assert (await client.get("/api/account")).status_code == 401
        bad = await client.get("/api/account", headers={"Authorization": "Bearer not-a-jwt"})
        assert bad.status_code == 401
        assert "detail" in bad.json()

        expired_token = _make_token(exp_delta_seconds=-10)
        exp_resp = await client.get(
            "/api/account",
            headers={"Authorization": f"Bearer {expired_token}"},
        )
        assert exp_resp.status_code == 401


@pytest.mark.anyio
async def test_initial_seed_account_profile_plans_proposals_history() -> None:
    client, _, headers = _build_env()
    async with client:
        acc = await client.get("/api/account", headers=headers)
        assert acc.status_code == 200
        assert acc.json() == {
            "pesos": 788,
            "dolares": 871,
            "rendimiento": 415,
            "rate": 1280,
            "mode": "demo",
            "belotag": None,
            "username": None,
        }

        prof = await client.get("/api/profile", headers=headers)
        assert prof.status_code == 200
        assert prof.json() == {
            "income": 1200,
            "income_every": "una vez por mes",
            "spend": 840,
            "rate": 1280,
        }

        active = (await client.get("/api/plans/active", headers=headers)).json()
        assert active["plan"]["rule"]["kind"] == "save_pct"
        assert active["plan"]["rule"]["value"] == 30
        assert active["plan"]["since"] == "1 oct"
        assert active["plan"]["paused"] is False

        past = (await client.get("/api/plans/past", headers=headers)).json()
        assert len(past["past_plans"]) == 1
        assert past["past_plans"][0]["rule"]["value"] == 20

        props = (await client.get("/api/proposals?status=pending", headers=headers)).json()["proposals"]
        assert len(props) == 1
        assert props[0]["d_pesos"] == -360
        assert props[0]["d_dolares"] == 360

        detail = await client.get(f"/api/proposals/{props[0]['id']}", headers=headers)
        assert detail.status_code == 200
        assert detail.json()["id"] == props[0]["id"]

        hist = (await client.get("/api/history", headers=headers)).json()["items"]
        assert len(hist) == 5
        assert hist[0]["title"] == "Ganaste por rendimiento"


@pytest.mark.anyio
async def test_interpret_fallback_all_kinds_and_ambiguous() -> None:
    client, _, headers = _build_env()
    cases = [
        ("Guardar el 30 % de lo que cobro en dólares", "save_pct", 30),
        ("Guardar el 18 % de lo que cobro", "save_pct", 20),
        ("Guardar US$200 de cada cobro", "save_fixed", 200),
        ("Poner a rendir lo que no use en 10 días", "yield_idle", 10),
        ("Pasar a pesos si el dólar baja de 1.250", "convert_on_rate", 1250),
        ("Comprar dólares si el dólar baja de 1236", "buy_on_rate", 1240),
        ("Comprar US$150 todos los meses", "buy_monthly", 150),
        ("Guardar el 25 % hasta juntar US$3.000", "save_goal", 25),
        ("Guardar el 22 % hasta juntar US$1.800", "save_goal", 20),
    ]
    async with client:
        for text, expected_kind, expected_value in cases:
            resp = await client.post("/api/plans/interpret", json={"text": text}, headers=headers)
            assert resp.status_code == 200, text
            data = resp.json()
            assert data["understood"] is True, text
            assert data["rule"]["kind"] == expected_kind
            assert data["rule"]["value"] == expected_value

        amb = await client.post(
            "/api/plans/interpret",
            json={"text": "quiero ahorrar algo"},
            headers=headers,
        )
        assert amb.status_code == 200
        assert amb.json()["understood"] is False
        assert amb.json()["rule"] is None
        assert amb.json()["reason"] == "ambiguous"


@pytest.mark.anyio
async def test_simulate_and_activate_flow() -> None:
    client, _, headers = _build_env()
    rule = {"kind": "save_pct", "value": 30, "limit": 500, "cushion": 200000, "goal": 0}

    async with client:
        bad_act = await client.post(
            "/api/plans/activate",
            json={"rule": rule, "simulation_hash": "sim_invalid0"},
            headers=headers,
        )
        assert bad_act.status_code == 400

        sim = await client.post("/api/plans/simulate", json={"rule": rule}, headers=headers)
        assert sim.status_code == 200
        sim_data = sim.json()
        assert sim_data["months"] == ["jun", "jul", "ago", "sep", "oct", "nov"]
        # Simulación con la cotización real de cada mes (simulator.py).
        assert sim_data["hecho"] == [1037, 1357, 1766, 1986, 2445, 2737]
        assert sim_data["con_plan"] == [1041, 1383, 1758, 2084, 2463, 2812]
        assert [s["delta"] for s in sim_data["scenarios"]] == [222, 0, -432]
        assert sim_data["rates"] == [1180, 1240, 1190, 1310, 1240, 1280]
        assert len(sim_data["detail"]) == 6
        sep = sim_data["detail"][3]
        assert sep["rate_change_pct"] > 9 and sep["usd_moved"] == 360 and sep["delta"] > 0
        assert "subió 10 %" in sep["note"]
        assert "US$75 más" in sim_data["summary"]

        act = await client.post(
            "/api/plans/activate",
            json={"rule": rule, "simulation_hash": sim_data["simulation_hash"]},
            headers=headers,
        )
        assert act.status_code == 200
        assert act.json()["plan"]["since"] == "hoy"

        past = (await client.get("/api/plans/past", headers=headers)).json()["past_plans"]
        assert len(past) == 2

        for kind, val, goal in [
            (RuleKind.SAVE_FIXED, 200, 0),
            (RuleKind.YIELD_IDLE, 7, 0),
            (RuleKind.CONVERT_ON_RATE, 1250, 0),
            (RuleKind.BUY_ON_RATE, 1250, 0),
            (RuleKind.BUY_MONTHLY, 250, 0),
            (RuleKind.SAVE_GOAL, 30, 2000),
        ]:
            r = PlanRule(kind=kind, value=val, goal=goal).canonical_dict()
            res = await client.post("/api/plans/simulate", json={"rule": r}, headers=headers)
            assert res.status_code == 200
            assert len(res.json()["con_plan"]) == 6


@pytest.mark.anyio
async def test_approve_idempotent_reject_and_conflicts() -> None:
    client, store, headers = _build_env()
    async with client:
        props = (await client.get("/api/proposals?status=pending", headers=headers)).json()["proposals"]
        prop_id = props[0]["id"]

        idem_key = "550e8400-e29b-41d4-a716-446655440000"
        ok1 = await client.post(
            f"/api/proposals/{prop_id}/approve",
            json={"idempotency_key": idem_key},
            headers=headers,
        )
        assert ok1.status_code == 200
        assert ok1.json()["status"] == "executed"
        assert ok1.json()["account"]["pesos"] == 428
        assert ok1.json()["account"]["dolares"] == 1231

        ok2 = await client.post(
            f"/api/proposals/{prop_id}/approve",
            json={"idempotency_key": idem_key},
            headers=headers,
        )
        assert ok2.status_code == 200
        assert ok2.json()["account"]["dolares"] == 1231

        inc = await client.post("/api/events/income", json={"amount_usd": 1200}, headers=headers)
        assert inc.status_code == 200
        assert inc.json()["proposals_created"] == 1
        p2 = (await client.get("/api/proposals?status=pending", headers=headers)).json()["proposals"][0]
        rej = await client.post(f"/api/proposals/{p2['id']}/reject", json={}, headers=headers)
        assert rej.status_code == 200
        assert rej.json()["status"] == "rejected"

        await client.post("/api/events/income", json={"amount_usd": 1200}, headers=headers)
        p3 = (await client.get("/api/proposals?status=pending", headers=headers)).json()["proposals"][0]
        await client.post("/api/events/rate", json={"delta_pct": 0.05}, headers=headers)
        conflict = await client.post(
            f"/api/proposals/{p3['id']}/approve",
            json={"idempotency_key": "key-after-rate-change"},
            headers=headers,
        )
        assert conflict.status_code == 409
        c_data = conflict.json()
        assert c_data["status"] == "cancelled_rate_changed"
        assert c_data["replacement_proposal_id"]

        rep_id = c_data["replacement_proposal_id"]
        for row in store.proposals[TEST_USER_ID]:
            if row["id"] == rep_id:
                row["expires_at"] = (utc_now() - timedelta(minutes=5)).isoformat()
        exp = await client.post(
            f"/api/proposals/{rep_id}/approve",
            json={"idempotency_key": "key-expired"},
            headers=headers,
        )
        assert exp.status_code == 409
        assert exp.json()["status"] == "expired"


@pytest.mark.anyio
async def test_pause_tick_and_reset_demo() -> None:
    client, _, headers = _build_env()
    async with client:
        p = await client.post("/api/plans/active/pause", json={"paused": True}, headers=headers)
        assert p.status_code == 200
        assert p.json()["plan"]["paused"] is True
        assert (await client.get("/api/proposals?status=pending", headers=headers)).json()["proposals"] == []

        rule = {"kind": "yield_idle", "value": 7, "limit": 500, "cushion": 200000, "goal": 0}
        sim = (await client.post("/api/plans/simulate", json={"rule": rule}, headers=headers)).json()
        await client.post(
            "/api/plans/activate",
            json={"rule": rule, "simulation_hash": sim["simulation_hash"]},
            headers=headers,
        )

        tick = await client.post("/api/events/tick", json={"days": 7}, headers=headers)
        assert tick.status_code == 200
        assert tick.json()["proposals_created"] == 1

        reset = await client.post("/api/demo/reset", json={}, headers=headers)
        assert reset.status_code == 200
        assert reset.json() == {"ok": True}
        acc = (await client.get("/api/account", headers=headers)).json()
        assert acc["pesos"] == 788
        assert acc["dolares"] == 871
        assert acc["rendimiento"] == 415
        assert (
            len((await client.get("/api/proposals?status=pending", headers=headers)).json()["proposals"])
            == 1
        )


@pytest.mark.anyio
async def test_interpret_with_deepseek_mock(monkeypatch: pytest.MonkeyPatch) -> None:
    client, _, headers = _build_env(deepseek_api_key="sk-test-deepseek")

    class FakeResponse:
        def raise_for_status(self) -> None:
            return None

        def json(self) -> dict[str, Any]:
            return {
                "choices": [
                    {
                        "message": {
                            "content": '{"understood": true, "rule": {"kind": "save_pct", "value": 35, "limit": 500, "cushion": 200000, "goal": 0}}'
                        }
                    }
                ]
            }

    class FakeAsyncClient:
        def __init__(self, *args: Any, **kwargs: Any) -> None:
            pass

        async def __aenter__(self) -> "FakeAsyncClient":
            return self

        async def __aexit__(self, *args: Any) -> None:
            return None

        async def post(self, *args: Any, **kwargs: Any) -> FakeResponse:
            return FakeResponse()

    import api._ramas.interpreter as interpreter_mod

    monkeypatch.setattr(interpreter_mod.httpx, "AsyncClient", FakeAsyncClient)

    async with client:
        resp = await client.post(
            "/api/plans/interpret",
            json={"text": "quiero apartar un treinta y cinco por ciento de cada sueldo"},
            headers=headers,
        )
    assert resp.status_code == 200
    data = resp.json()
    assert data["understood"] is True
    assert data["rule"]["kind"] == "save_pct"
    assert data["rule"]["value"] == 35


@pytest.mark.anyio
async def test_username_availability_public_endpoint() -> None:
    client, store, _ = _build_env()
    store.create_registered_account("22222222-2222-4222-8222-222222222222", "juan_perez")

    async with client:
        ok = await client.get("/api/auth/username-available", params={"username": "Maria_99"})
        assert ok.status_code == 200
        assert ok.json() == {"username": "maria_99", "available": True, "reason": None}

        taken = await client.get("/api/auth/username-available", params={"username": "JUAN_PEREZ"})
        assert taken.status_code == 200
        assert taken.json()["available"] is False
        assert taken.json()["username"] == "juan_perez"
        assert taken.json()["reason"]

        short = await client.get("/api/auth/username-available", params={"username": "ab"})
        assert short.status_code == 200
        assert short.json()["available"] is False
        assert short.json()["reason"]

        bad_chars = await client.get("/api/auth/username-available", params={"username": "juan-perez!"})
        assert bad_chars.status_code == 200
        assert bad_chars.json()["available"] is False
        assert bad_chars.json()["reason"]


@pytest.mark.anyio
async def test_registered_user_clean_account_and_demo_endpoints_blocked() -> None:
    client, store, _ = _build_env()
    reg_user_id = "33333333-3333-4333-8333-333333333333"
    store.create_registered_account(reg_user_id, "ana_ramas")
    headers = {"Authorization": f"Bearer {_make_token(reg_user_id)}"}

    async with client:
        acc = await client.get("/api/account", headers=headers)
        assert acc.status_code == 200
        assert acc.json() == {
            "pesos": 0,
            "dolares": 0,
            "rendimiento": 0,
            "rate": 1280,
            "mode": "live",
            "belotag": None,
            "username": "ana_ramas",
        }

        assert (await client.get("/api/plans/active", headers=headers)).json() == {"plan": None}
        assert (await client.get("/api/proposals?status=pending", headers=headers)).json() == {
            "proposals": []
        }
        assert (await client.get("/api/history", headers=headers)).json() == {"items": []}

        for path, body in [
            ("/api/events/income", {"amount_usd": 1000}),
            ("/api/events/rate", {"delta_pct": -0.05}),
            ("/api/events/tick", {"days": 7}),
            ("/api/demo/reset", {}),
        ]:
            resp = await client.post(path, json=body, headers=headers)
            assert resp.status_code == 403, path
            assert resp.json()["detail"] == "Solo disponible en modo demo."
