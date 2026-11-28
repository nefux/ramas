from __future__ import annotations

import uuid
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from typing import Any, Protocol

import httpx
from fastapi import HTTPException, status

from . import secrets_box
from .config import Settings
from .engine import (
    DEMO_RULE,
    PAST_DEMO_RULE,
    build_save_proposal,
    initial_demo_history,
    utc_now,
)
from .schemas import (
    HistoryIcon,
    HistoryItem,
    HistoryKV,
    HistoryStatus,
    PlanRule,
    Proposal,
    ProposalLine,
    RuleKind,
)


def _parse_dt(val: str | datetime) -> datetime:
    if isinstance(val, datetime):
        return val.astimezone(timezone.utc) if val.tzinfo else val.replace(tzinfo=timezone.utc)
    dt = datetime.fromisoformat(val.replace("Z", "+00:00"))
    return dt.astimezone(timezone.utc) if dt.tzinfo else dt.replace(tzinfo=timezone.utc)


def _proposal_from_row(row: dict[str, Any]) -> Proposal:
    return Proposal(
        id=row["id"],
        title=row["title"],
        action=row["action"],
        done_title=row["done_title"],
        rejected_title=row["rejected_title"],
        lines=[ProposalLine.model_validate(line) for line in (row.get("lines") or [])],
        reason=row["reason"],
        rate=float(row["rate"]),
        expires_at=_parse_dt(row["expires_at"]),
        d_pesos=float(row.get("d_pesos", 0)),
        d_dolares=float(row.get("d_dolares", 0)),
        d_rend=float(row.get("d_rend", 0)),
    )


def _history_from_row(row: dict[str, Any]) -> HistoryItem:
    return HistoryItem(
        id=row["id"],
        day=row["day_label"],
        time=row["time_label"],
        title=row["title"],
        sub=row["sub"],
        amount=float(row.get("amount", 0)),
        status=HistoryStatus(row["status"]),
        icon=HistoryIcon(row["icon"]),
        why=row["why"],
        kv=[HistoryKV.model_validate(item) for item in (row.get("kv") or [])],
        tech=row.get("tech", "demo"),
    )


def _rule_from_plan_row(row: dict[str, Any]) -> PlanRule:
    return PlanRule(
        kind=RuleKind(row["kind"]),
        value=float(row["value"]),
        limit=float(row["limit_usd"]),
        cushion=float(row["cushion_ars"]),
        goal=float(row.get("goal_usd", 0)),
    )


class Store(Protocol):
    async def ensure_seeded(self, user_id: str) -> dict[str, Any]: ...
    async def get_account(self, user_id: str) -> dict[str, Any] | None: ...
    async def is_username_taken(self, username: str) -> bool: ...
    async def update_account(self, user_id: str, patch: dict[str, Any]) -> dict[str, Any]: ...

    async def get_active_plan_row(self, user_id: str) -> dict[str, Any] | None: ...
    async def list_past_plan_rows(self, user_id: str) -> list[dict[str, Any]]: ...
    async def activate_plan(
        self,
        user_id: str,
        rule: PlanRule,
        simulation_hash: str,
    ) -> dict[str, Any]: ...
    async def set_plan_paused(self, user_id: str, plan_id: str, paused: bool) -> dict[str, Any]: ...

    async def save_simulation(
        self,
        user_id: str,
        simulation_hash: str,
        rule: PlanRule,
        result: dict[str, Any],
    ) -> None: ...
    async def get_simulation(self, user_id: str, simulation_hash: str) -> dict[str, Any] | None: ...

    async def list_proposal_rows(
        self,
        user_id: str,
        status_filter: str | None = None,
    ) -> list[dict[str, Any]]: ...
    async def get_proposal_row(self, user_id: str, proposal_id: str) -> dict[str, Any] | None: ...
    async def create_proposal(
        self,
        user_id: str,
        proposal: Proposal,
        plan_id: str | None = None,
    ) -> dict[str, Any]: ...
    async def update_proposal(
        self,
        user_id: str,
        proposal_id: str,
        patch: dict[str, Any],
    ) -> dict[str, Any]: ...
    async def cancel_pending_proposals(self, user_id: str) -> int: ...

    async def list_history_rows(
        self,
        user_id: str,
        status_filter: str | None = None,
    ) -> list[dict[str, Any]]: ...
    async def add_history_row(self, row: dict[str, Any]) -> dict[str, Any]: ...

    async def reset_demo(self, user_id: str) -> None: ...

    async def get_belo_connection(self, user_id: str) -> dict[str, Any] | None: ...
    async def save_belo_connection(self, user_id: str, data: dict[str, Any]) -> None: ...
    async def delete_belo_connection(self, user_id: str) -> None: ...
    async def save_oauth_state(self, state: str, payload: dict[str, Any]) -> None: ...
    async def pop_oauth_state(self, state: str) -> dict[str, Any] | None: ...
    async def list_belo_user_ids(self) -> list[str]: ...


class SupabaseStore:
    """Acceso liviano a Supabase PostgREST vía httpx (optimizado para Vercel Serverless)."""

    def __init__(self, settings: Settings) -> None:
        if not settings.has_supabase:
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail="Falta configurar SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY en el servidor.",
            )
        self._rest_url = f"{settings.supabase_url.rstrip('/')}/rest/v1"
        key = settings.supabase_service_role_key
        # Clave para cifrar los tokens de belo (ver secrets_box.py).
        self._token_key = secrets_box.key_material(settings.belo_token_key, key)
        self._headers = {
            "apikey": key,
            "Content-Type": "application/json",
            "Prefer": "return=representation",
        }
        # Las claves nuevas `sb_secret_...` se envían solo en `apikey`;
        # las legacy `service_role` (JWT) requieren además `Authorization: Bearer`.
        if not key.startswith("sb_secret_"):
            self._headers["Authorization"] = f"Bearer {key}"

    async def _req(
        self,
        method: str,
        table: str,
        *,
        params: dict[str, str] | None = None,
        json_body: Any = None,
        extra_headers: dict[str, str] | None = None,
    ) -> Any:
        headers = dict(self._headers)
        if extra_headers:
            headers.update(extra_headers)
        async with httpx.AsyncClient(timeout=15.0) as client:
            resp = await client.request(
                method,
                f"{self._rest_url}/{table}",
                params=params,
                json=json_body,
                headers=headers,
            )
        if resp.status_code >= 400:
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error de base de datos ({resp.status_code}).",
            )
        if not resp.content:
            return None
        return resp.json()

    async def get_account(self, user_id: str) -> dict[str, Any] | None:
        rows = await self._req(
            "GET",
            "accounts",
            params={"user_id": f"eq.{user_id}", "select": "*"},
        )
        return rows[0] if rows else None

    async def is_username_taken(self, username: str) -> bool:
        rows = await self._req(
            "GET",
            "accounts",
            params={"username": f"eq.{username.lower()}", "select": "user_id", "limit": "1"},
        )
        return bool(rows)

    async def ensure_seeded(self, user_id: str) -> dict[str, Any]:
        existing = await self.get_account(user_id)
        if existing is not None:
            return existing

        now = utc_now()
        account_row = {
            "user_id": user_id,
            "pesos": 788,
            "dolares": 871,
            "rendimiento": 415,
            "rate": 1280,
            "mode": "demo",
            "belotag": None,
            "income": 1200,
            "income_every": "una vez por mes",
            "spend": 840,
            "goal_saved": 0,
        }
        created_accounts = await self._req(
            "POST",
            "accounts",
            json_body=account_row,
            extra_headers={"Prefer": "return=representation,resolution=ignore-duplicates"},
        )
        if not created_accounts:
            # Otro request concurrente ya inicializó el usuario
            seeded = await self.get_account(user_id)
            assert seeded is not None
            return seeded

        past_plan_row = {
            "user_id": user_id,
            "kind": PAST_DEMO_RULE.kind.value,
            "value": PAST_DEMO_RULE.value,
            "limit_usd": PAST_DEMO_RULE.limit,
            "cushion_ars": PAST_DEMO_RULE.cushion,
            "goal_usd": PAST_DEMO_RULE.goal,
            "status": "past",
            "paused": False,
            "since_label": "1 jun",
            "until_label": "30 sep",
            "activated_at": (now - timedelta(days=179)).isoformat(),
            "ended_at": (now - timedelta(days=57)).isoformat(),
        }
        active_plan_row = {
            "user_id": user_id,
            "kind": DEMO_RULE.kind.value,
            "value": DEMO_RULE.value,
            "limit_usd": DEMO_RULE.limit,
            "cushion_ars": DEMO_RULE.cushion,
            "goal_usd": DEMO_RULE.goal,
            "status": "active",
            "paused": False,
            "since_label": "1 oct",
            "until_label": None,
            "activated_at": (now - timedelta(days=56)).isoformat(),
        }
        await self._req("POST", "plans", json_body=past_plan_row)
        active_created = await self._req("POST", "plans", json_body=active_plan_row)
        active_plan_id = active_created[0]["id"] if active_created else None

        await self._req("POST", "history_items", json_body=initial_demo_history(user_id, now))

        proposal, _ = build_save_proposal(
            amount_usd=1200,
            rule=DEMO_RULE,
            pesos_usd=788,
            rate=1280,
            goal_saved=0,
            now=now,
        )
        if proposal is not None:
            await self.create_proposal(user_id, proposal, plan_id=active_plan_id)

        return created_accounts[0]

    async def update_account(self, user_id: str, patch: dict[str, Any]) -> dict[str, Any]:
        rows = await self._req(
            "PATCH",
            "accounts",
            params={"user_id": f"eq.{user_id}"},
            json_body=patch,
        )
        return rows[0]

    async def get_active_plan_row(self, user_id: str) -> dict[str, Any] | None:
        rows = await self._req(
            "GET",
            "plans",
            params={"user_id": f"eq.{user_id}", "status": "eq.active", "select": "*"},
        )
        return rows[0] if rows else None

    async def list_past_plan_rows(self, user_id: str) -> list[dict[str, Any]]:
        return await self._req(
            "GET",
            "plans",
            params={
                "user_id": f"eq.{user_id}",
                "status": "eq.past",
                "order": "activated_at.desc",
                "select": "*",
            },
        )

    async def activate_plan(
        self,
        user_id: str,
        rule: PlanRule,
        simulation_hash: str,
    ) -> dict[str, Any]:
        now = utc_now()
        current = await self.get_active_plan_row(user_id)
        if current is not None:
            await self._req(
                "PATCH",
                "plans",
                params={"id": f"eq.{current['id']}", "user_id": f"eq.{user_id}"},
                json_body={
                    "status": "past",
                    "until_label": "hoy",
                    "ended_at": now.isoformat(),
                },
            )
        new_row = {
            "user_id": user_id,
            "kind": rule.kind.value,
            "value": rule.value,
            "limit_usd": rule.limit,
            "cushion_ars": rule.cushion,
            "goal_usd": rule.goal if rule.kind == RuleKind.SAVE_GOAL else 0,
            "status": "active",
            "paused": False,
            "since_label": "hoy",
            "until_label": None,
            "simulation_hash": simulation_hash,
            "activated_at": now.isoformat(),
        }
        created = await self._req("POST", "plans", json_body=new_row)
        return created[0]

    async def set_plan_paused(self, user_id: str, plan_id: str, paused: bool) -> dict[str, Any]:
        rows = await self._req(
            "PATCH",
            "plans",
            params={"id": f"eq.{plan_id}", "user_id": f"eq.{user_id}"},
            json_body={"paused": paused},
        )
        return rows[0]

    async def save_simulation(
        self,
        user_id: str,
        simulation_hash: str,
        rule: PlanRule,
        result: dict[str, Any],
    ) -> None:
        await self._req(
            "POST",
            "simulations",
            json_body={
                "user_id": user_id,
                "simulation_hash": simulation_hash,
                "rule": rule.canonical_dict(),
                "result": result,
            },
            extra_headers={"Prefer": "return=minimal,resolution=merge-duplicates"},
        )

    async def get_simulation(self, user_id: str, simulation_hash: str) -> dict[str, Any] | None:
        rows = await self._req(
            "GET",
            "simulations",
            params={
                "user_id": f"eq.{user_id}",
                "simulation_hash": f"eq.{simulation_hash}",
                "select": "*",
            },
        )
        return rows[0] if rows else None

    async def list_proposal_rows(
        self,
        user_id: str,
        status_filter: str | None = None,
    ) -> list[dict[str, Any]]:
        params = {
            "user_id": f"eq.{user_id}",
            "order": "created_at.desc",
            "select": "*",
        }
        if status_filter:
            params["status"] = f"eq.{status_filter}"
        return await self._req("GET", "proposals", params=params)

    async def get_proposal_row(self, user_id: str, proposal_id: str) -> dict[str, Any] | None:
        rows = await self._req(
            "GET",
            "proposals",
            params={"user_id": f"eq.{user_id}", "id": f"eq.{proposal_id}", "select": "*"},
        )
        return rows[0] if rows else None

    async def create_proposal(
        self,
        user_id: str,
        proposal: Proposal,
        plan_id: str | None = None,
    ) -> dict[str, Any]:
        payload = {
            "id": proposal.id,
            "user_id": user_id,
            "plan_id": plan_id,
            "status": "pending",
            "title": proposal.title,
            "action": proposal.action,
            "done_title": proposal.done_title,
            "rejected_title": proposal.rejected_title,
            "lines": [line.model_dump() for line in proposal.lines],
            "reason": proposal.reason,
            "rate": proposal.rate,
            "expires_at": proposal.expires_at.isoformat(),
            "d_pesos": proposal.d_pesos,
            "d_dolares": proposal.d_dolares,
            "d_rend": proposal.d_rend,
        }
        rows = await self._req("POST", "proposals", json_body=payload)
        return rows[0]

    async def update_proposal(
        self,
        user_id: str,
        proposal_id: str,
        patch: dict[str, Any],
    ) -> dict[str, Any]:
        rows = await self._req(
            "PATCH",
            "proposals",
            params={"user_id": f"eq.{user_id}", "id": f"eq.{proposal_id}"},
            json_body=patch,
        )
        return rows[0]

    async def cancel_pending_proposals(self, user_id: str) -> int:
        rows = await self._req(
            "PATCH",
            "proposals",
            params={"user_id": f"eq.{user_id}", "status": "eq.pending"},
            json_body={"status": "cancelled", "decided_at": utc_now().isoformat()},
        )
        return len(rows or [])

    async def list_history_rows(
        self,
        user_id: str,
        status_filter: str | None = None,
    ) -> list[dict[str, Any]]:
        params = {
            "user_id": f"eq.{user_id}",
            "order": "created_at.desc",
            "select": "*",
        }
        if status_filter:
            params["status"] = f"eq.{status_filter}"
        return await self._req("GET", "history_items", params=params)

    async def add_history_row(self, row: dict[str, Any]) -> dict[str, Any]:
        rows = await self._req("POST", "history_items", json_body=row)
        return rows[0]

    async def reset_demo(self, user_id: str) -> None:
        for table in ("proposals", "history_items", "simulations", "plans", "accounts"):
            await self._req(
                "DELETE",
                table,
                params={"user_id": f"eq.{user_id}"},
                extra_headers={"Prefer": "return=minimal"},
            )
        await self.ensure_seeded(user_id)

    async def _optional_req(
        self,
        method: str,
        table: str,
        *,
        params: dict[str, str] | None = None,
        json_body: Any = None,
        extra_headers: dict[str, str] | None = None,
    ) -> Any:
        headers = dict(self._headers)
        if extra_headers:
            headers.update(extra_headers)
        async with httpx.AsyncClient(timeout=15.0) as client:
            resp = await client.request(
                method,
                f"{self._rest_url}/{table}",
                params=params,
                json=json_body,
                headers=headers,
            )
        if resp.status_code in (404, 400):
            return None
        if resp.status_code >= 500:
            raise HTTPException(
                status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
                detail=f"Error de base de datos ({resp.status_code}).",
            )
        if not resp.content:
            return None
        return resp.json()

    async def get_belo_connection(self, user_id: str) -> dict[str, Any] | None:
        rows = await self._optional_req(
            "GET",
            "belo_connections",
            params={"user_id": f"eq.{user_id}", "select": "*"},
        )
        return secrets_box.decrypt_row(rows[0], self._token_key) if rows else None

    async def save_belo_connection(self, user_id: str, data: dict[str, Any]) -> None:
        payload = secrets_box.encrypt_row({"user_id": user_id, **data}, self._token_key)
        await self._optional_req(
            "POST",
            "belo_connections",
            json_body=payload,
            extra_headers={"Prefer": "return=minimal,resolution=merge-duplicates"},
        )

    async def delete_belo_connection(self, user_id: str) -> None:
        await self._optional_req(
            "DELETE",
            "belo_connections",
            params={"user_id": f"eq.{user_id}"},
            extra_headers={"Prefer": "return=minimal"},
        )

    async def save_oauth_state(self, state: str, payload: dict[str, Any]) -> None:
        res = await self._optional_req(
            "POST",
            "belo_oauth_states",
            json_body={"state": state, **payload},
            extra_headers={"Prefer": "return=minimal"},
        )
        if res is None:
            # Fallback en memoria si la migración 0002 aún no se aplicó
            _FALLBACK_OAUTH_STATES[state] = dict(payload)

    async def pop_oauth_state(self, state: str) -> dict[str, Any] | None:
        rows = await self._optional_req(
            "DELETE",
            "belo_oauth_states",
            params={"state": f"eq.{state}"},
        )
        if rows:
            return rows[0]
        return _FALLBACK_OAUTH_STATES.pop(state, None)

    async def list_belo_user_ids(self) -> list[str]:
        rows = await self._req(
            "GET",
            "accounts",
            params={"mode": "eq.belo", "select": "user_id"},
        )
        return [str(r["user_id"]) for r in (rows or []) if r.get("user_id")]


_FALLBACK_OAUTH_STATES: dict[str, dict[str, Any]] = {}


@dataclass
class InMemoryStore:
    """Tienda en memoria con la misma semántica que SupabaseStore (para tests automatizados)."""

    accounts: dict[str, dict[str, Any]] = field(default_factory=dict)
    plans: dict[str, list[dict[str, Any]]] = field(default_factory=dict)
    proposals: dict[str, list[dict[str, Any]]] = field(default_factory=dict)
    history: dict[str, list[dict[str, Any]]] = field(default_factory=dict)
    simulations: dict[tuple[str, str], dict[str, Any]] = field(default_factory=dict)

    belo_connections: dict[str, dict[str, Any]] = field(default_factory=dict)
    oauth_states: dict[str, dict[str, Any]] = field(default_factory=dict)

    async def get_account(self, user_id: str) -> dict[str, Any] | None:
        acc = self.accounts.get(user_id)
        return dict(acc) if acc else None

    async def is_username_taken(self, username: str) -> bool:
        target = username.lower()
        return any(
            (acc.get("username") or "").lower() == target
            for acc in self.accounts.values()
        )

    def create_registered_account(self, user_id: str, username: str) -> dict[str, Any]:
        """Simula el trigger de Postgres para usuarios registrados (cuenta limpia en $0)."""
        acc = {
            "user_id": user_id,
            "username": username.lower(),
            "pesos": 0.0,
            "dolares": 0.0,
            "rendimiento": 0.0,
            "rate": 1280.0,
            "mode": "live",
            "belotag": None,
            "income": 0.0,
            "income_every": "una vez por mes",
            "spend": 0.0,
            "goal_saved": 0.0,
        }
        self.accounts[user_id] = acc
        self.plans.setdefault(user_id, [])
        self.proposals.setdefault(user_id, [])
        self.history.setdefault(user_id, [])
        return dict(acc)

    async def ensure_seeded(self, user_id: str) -> dict[str, Any]:
        if user_id in self.accounts:
            return dict(self.accounts[user_id])

        now = utc_now()
        self.accounts[user_id] = {
            "user_id": user_id,
            "pesos": 788.0,
            "dolares": 871.0,
            "rendimiento": 415.0,
            "rate": 1280.0,
            "mode": "demo",
            "belotag": None,
            "income": 1200.0,
            "income_every": "una vez por mes",
            "spend": 840.0,
            "goal_saved": 0.0,
        }
        past_id = str(uuid.uuid4())
        active_id = str(uuid.uuid4())
        self.plans[user_id] = [
            {
                "id": past_id,
                "user_id": user_id,
                "kind": PAST_DEMO_RULE.kind.value,
                "value": PAST_DEMO_RULE.value,
                "limit_usd": PAST_DEMO_RULE.limit,
                "cushion_ars": PAST_DEMO_RULE.cushion,
                "goal_usd": PAST_DEMO_RULE.goal,
                "status": "past",
                "paused": False,
                "since_label": "1 jun",
                "until_label": "30 sep",
                "activated_at": (now - timedelta(days=179)).isoformat(),
                "ended_at": (now - timedelta(days=57)).isoformat(),
            },
            {
                "id": active_id,
                "user_id": user_id,
                "kind": DEMO_RULE.kind.value,
                "value": DEMO_RULE.value,
                "limit_usd": DEMO_RULE.limit,
                "cushion_ars": DEMO_RULE.cushion,
                "goal_usd": DEMO_RULE.goal,
                "status": "active",
                "paused": False,
                "since_label": "1 oct",
                "until_label": None,
                "activated_at": (now - timedelta(days=56)).isoformat(),
                "ended_at": None,
            },
        ]
        self.history[user_id] = initial_demo_history(user_id, now)
        self.proposals[user_id] = []

        proposal, _ = build_save_proposal(
            amount_usd=1200,
            rule=DEMO_RULE,
            pesos_usd=788,
            rate=1280,
            goal_saved=0,
            now=now,
        )
        if proposal is not None:
            await self.create_proposal(user_id, proposal, plan_id=active_id)

        return dict(self.accounts[user_id])

    async def update_account(self, user_id: str, patch: dict[str, Any]) -> dict[str, Any]:
        self.accounts[user_id].update(patch)
        return dict(self.accounts[user_id])

    async def get_active_plan_row(self, user_id: str) -> dict[str, Any] | None:
        for row in self.plans.get(user_id, []):
            if row["status"] == "active":
                return dict(row)
        return None

    async def list_past_plan_rows(self, user_id: str) -> list[dict[str, Any]]:
        past = [dict(r) for r in self.plans.get(user_id, []) if r["status"] == "past"]
        past.sort(key=lambda r: r["activated_at"], reverse=True)
        return past

    async def activate_plan(
        self,
        user_id: str,
        rule: PlanRule,
        simulation_hash: str,
    ) -> dict[str, Any]:
        now = utc_now()
        for row in self.plans.setdefault(user_id, []):
            if row["status"] == "active":
                row["status"] = "past"
                row["until_label"] = "hoy"
                row["ended_at"] = now.isoformat()
        new_row = {
            "id": str(uuid.uuid4()),
            "user_id": user_id,
            "kind": rule.kind.value,
            "value": rule.value,
            "limit_usd": rule.limit,
            "cushion_ars": rule.cushion,
            "goal_usd": rule.goal if rule.kind == RuleKind.SAVE_GOAL else 0,
            "status": "active",
            "paused": False,
            "since_label": "hoy",
            "until_label": None,
            "simulation_hash": simulation_hash,
            "activated_at": now.isoformat(),
            "ended_at": None,
        }
        self.plans[user_id].append(new_row)
        return dict(new_row)

    async def set_plan_paused(self, user_id: str, plan_id: str, paused: bool) -> dict[str, Any]:
        for row in self.plans.get(user_id, []):
            if row["id"] == plan_id:
                row["paused"] = paused
                return dict(row)
        raise KeyError(plan_id)

    async def save_simulation(
        self,
        user_id: str,
        simulation_hash: str,
        rule: PlanRule,
        result: dict[str, Any],
    ) -> None:
        self.simulations[(user_id, simulation_hash)] = {
            "user_id": user_id,
            "simulation_hash": simulation_hash,
            "rule": rule.canonical_dict(),
            "result": result,
        }

    async def get_simulation(self, user_id: str, simulation_hash: str) -> dict[str, Any] | None:
        sim = self.simulations.get((user_id, simulation_hash))
        return dict(sim) if sim else None

    async def list_proposal_rows(
        self,
        user_id: str,
        status_filter: str | None = None,
    ) -> list[dict[str, Any]]:
        rows = [
            dict(r)
            for r in self.proposals.get(user_id, [])
            if status_filter is None or r["status"] == status_filter
        ]
        rows.sort(key=lambda r: r["created_at"], reverse=True)
        return rows

    async def get_proposal_row(self, user_id: str, proposal_id: str) -> dict[str, Any] | None:
        for row in self.proposals.get(user_id, []):
            if row["id"] == proposal_id:
                return dict(row)
        return None

    async def create_proposal(
        self,
        user_id: str,
        proposal: Proposal,
        plan_id: str | None = None,
    ) -> dict[str, Any]:
        row = {
            "id": proposal.id,
            "user_id": user_id,
            "plan_id": plan_id,
            "status": "pending",
            "title": proposal.title,
            "action": proposal.action,
            "done_title": proposal.done_title,
            "rejected_title": proposal.rejected_title,
            "lines": [line.model_dump() for line in proposal.lines],
            "reason": proposal.reason,
            "rate": proposal.rate,
            "expires_at": proposal.expires_at.isoformat(),
            "d_pesos": proposal.d_pesos,
            "d_dolares": proposal.d_dolares,
            "d_rend": proposal.d_rend,
            "idempotency_key": None,
            "replacement_proposal_id": None,
            "created_at": utc_now().isoformat(),
            "decided_at": None,
        }
        self.proposals.setdefault(user_id, []).append(row)
        return dict(row)

    async def update_proposal(
        self,
        user_id: str,
        proposal_id: str,
        patch: dict[str, Any],
    ) -> dict[str, Any]:
        for row in self.proposals.get(user_id, []):
            if row["id"] == proposal_id:
                row.update(patch)
                return dict(row)
        raise KeyError(proposal_id)

    async def cancel_pending_proposals(self, user_id: str) -> int:
        count = 0
        now = utc_now().isoformat()
        for row in self.proposals.get(user_id, []):
            if row["status"] == "pending":
                row["status"] = "cancelled"
                row["decided_at"] = now
                count += 1
        return count

    async def list_history_rows(
        self,
        user_id: str,
        status_filter: str | None = None,
    ) -> list[dict[str, Any]]:
        rows = [
            dict(r)
            for r in self.history.get(user_id, [])
            if status_filter is None or r["status"] == status_filter
        ]
        rows.sort(key=lambda r: r["created_at"], reverse=True)
        return rows

    async def add_history_row(self, row: dict[str, Any]) -> dict[str, Any]:
        copy = dict(row)
        copy.setdefault("created_at", utc_now().isoformat())
        self.history.setdefault(row["user_id"], []).append(copy)
        return dict(copy)

    async def reset_demo(self, user_id: str) -> None:
        self.accounts.pop(user_id, None)
        self.plans.pop(user_id, None)
        self.proposals.pop(user_id, None)
        self.history.pop(user_id, None)
        self.belo_connections.pop(user_id, None)
        for key in [k for k in self.simulations if k[0] == user_id]:
            del self.simulations[key]
        await self.ensure_seeded(user_id)

    async def get_belo_connection(self, user_id: str) -> dict[str, Any] | None:
        conn = self.belo_connections.get(user_id)
        return dict(conn) if conn else None

    async def save_belo_connection(self, user_id: str, data: dict[str, Any]) -> None:
        existing = self.belo_connections.setdefault(user_id, {"user_id": user_id})
        existing.update(data)

    async def delete_belo_connection(self, user_id: str) -> None:
        self.belo_connections.pop(user_id, None)

    async def save_oauth_state(self, state: str, payload: dict[str, Any]) -> None:
        self.oauth_states[state] = dict(payload)

    async def pop_oauth_state(self, state: str) -> dict[str, Any] | None:
        return self.oauth_states.pop(state, None)

    async def list_belo_user_ids(self) -> list[str]:
        return [
            uid
            for uid, acc in self.accounts.items()
            if acc.get("mode") == "belo"
        ]
