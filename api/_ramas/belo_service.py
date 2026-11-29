"""
Servicio de integración entre FastAPI (`api/_ramas`) y `belo_mcp`.

Permite que el backend y el agente lean balances/movimientos reales de belo,
evalúen reglas activas contra datos reales de belo, y ejecuten swaps aprobados
mediante BeloRamasBridge sin exponer tokens ni errores internos al usuario.
"""

from __future__ import annotations

from datetime import timedelta
from decimal import Decimal
from typing import Any, Optional

import logging

import httpx
from fastapi import HTTPException, status

from belo_mcp import (
    BeloAuthRequiredError,
    BeloMCPClient,
    BeloRamasBridge,
    BeloToolError,
    BeloTools,
)
from belo_mcp.client import TOKEN_FILE

from .agent import BeloAgent
from .belo_mock_data import SIMULATED_BELOTAG, SimulatedBeloMCPClient, get_simulated_belo_summary
from .config import Settings
from .engine import hhmm_now, new_history_id, utc_now
from .schemas import HistoryIcon, HistoryStatus, Proposal, RuleKind
from .store import Store, _parse_dt, _rule_from_plan_row

logger = logging.getLogger(__name__)


def _translate_belo_tool_error(exc: BeloToolError) -> HTTPException:
    """Convierte errores internos de belo MCP en mensajes seguros en español."""
    raw = str(exc).lower()
    if "insufficient" in raw or "insufficient_funds" in raw:
        return HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="No hay saldo suficiente en tu cuenta de belo para hacer esa operación. No se movió plata.",
        )
    if "rate_limited" in raw or "too many requests" in raw:
        return HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="belo recibió muchas consultas seguidas. Intentá de nuevo en unos segundos.",
        )
    if "expired" in raw:
        return HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="La cotización de belo venció antes de confirmarse. No se movió plata.",
        )
    return HTTPException(
        status_code=status.HTTP_502_BAD_GATEWAY,
        detail="belo no pudo completar la consulta en este momento. No se movió plata.",
    )


class BeloService:
    """Orquesta la conexión headless de cada usuario contra belo MCP."""

    def __init__(
        self,
        settings: Settings,
        store: Store,
        transport: Optional[httpx.AsyncBaseTransport] = None,
        llm_transport: Optional[httpx.AsyncBaseTransport] = None,
    ) -> None:
        self.settings = settings
        self.store = store
        self._transport = transport
        self._agent = BeloAgent(settings=settings, llm_transport=llm_transport)

    async def _resolve_token_source(self, user_id: str) -> tuple[Optional[dict[str, Any]], str]:
        """Resuelve tokens en orden: DB del usuario -> env BELO_* -> archivo local."""
        conn = await self.store.get_belo_connection(user_id)
        if conn and (conn.get("access_token") or conn.get("refresh_token")):
            return {
                "access_token": conn.get("access_token"),
                "refresh_token": conn.get("refresh_token"),
                "client_id": conn.get("client_id"),
                "token_endpoint": conn.get("token_endpoint") or self.settings.belo_token_endpoint,
            }, "user_db"

        if self.settings.has_belo_env_tokens:
            return {
                "access_token": self.settings.belo_access_token,
                "refresh_token": self.settings.belo_refresh_token,
                "client_id": self.settings.belo_client_id,
                "token_endpoint": self.settings.belo_token_endpoint,
            }, "env"

        if self.settings.belo_allow_local_token_file and TOKEN_FILE.exists():
            return None, "local_file"

        return None, "none"

    async def _open_bridge(self, user_id: str) -> tuple[BeloMCPClient, BeloRamasBridge]:
        tokens, source = await self._resolve_token_source(user_id)
        if source == "none":
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Tu cuenta todavía no está autorizada con belo. Conectala primero desde /api/belo/oauth/start.",
            )

        async def _on_tokens_updated(updated: dict[str, Any]) -> None:
            if source == "user_db":
                await self.store.save_belo_connection(user_id, updated)

        client = BeloMCPClient(
            mcp_url=self.settings.belo_mcp_url,
            oauth_discovery_url=self.settings.belo_oauth_discovery_url,
            token_file=TOKEN_FILE if self.settings.belo_allow_local_token_file else None,
            tokens=tokens,
            headless=True,
            allow_env_tokens=False,
            on_tokens_updated=_on_tokens_updated,
            transport=self._transport,
        )
        try:
            await client.connect()
        except BeloAuthRequiredError as exc:
            await client.close()
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="La autorización con belo venció o falta autorizar. Volvé a conectar tu cuenta belo.",
            ) from exc
        except httpx.HTTPError as exc:
            await client.close()
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail="No pudimos comunicarnos con belo en este momento.",
            ) from exc

        bridge = BeloRamasBridge(
            BeloTools(client),
            default_rate=Decimal(str(self.settings.belo_default_rate)),
        )
        return client, bridge

    async def get_status(self, user_id: str, acc_row: dict[str, Any]) -> dict[str, Any]:
        _, source = await self._resolve_token_source(user_id)
        mode = acc_row.get("mode", "demo")
        return {
            "connected": mode == "belo" and source != "none",
            "mode": mode,
            "belotag": acc_row.get("belotag"),
            "has_tokens": source != "none",
            "token_source": source,
        }

    async def start_web_oauth(self, user_id: str, redirect_uri: str) -> dict[str, str]:
        client = BeloMCPClient(
            mcp_url=self.settings.belo_mcp_url,
            oauth_discovery_url=self.settings.belo_oauth_discovery_url,
            token_file=None,
            headless=True,
            allow_env_tokens=False,
            transport=self._transport,
        )
        try:
            setup = await client.start_web_oauth(redirect_uri=redirect_uri)
        finally:
            await client.close()

        expires_at = (utc_now() + timedelta(minutes=10)).isoformat()
        await self.store.save_oauth_state(
            setup["state"],
            {
                "user_id": user_id,
                "code_verifier": setup["code_verifier"],
                "client_id": setup["client_id"],
                "token_endpoint": setup["token_endpoint"],
                "redirect_uri": redirect_uri,
                "expires_at": expires_at,
            },
        )
        return {"auth_url": setup["auth_url"], "state": setup["state"]}

    async def finish_web_oauth(self, *, code: str, state: str) -> dict[str, Any]:
        state_row = await self.store.pop_oauth_state(state)
        if state_row is None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="El estado de autorización OAuth no existe o ya fue usado.",
            )
        if utc_now() > _parse_dt(state_row["expires_at"]):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="La sesión de autorización OAuth venció. Iniciá el flujo de nuevo.",
            )

        user_id = state_row["user_id"]
        await self.store.ensure_seeded(user_id)

        client = BeloMCPClient(
            mcp_url=self.settings.belo_mcp_url,
            oauth_discovery_url=self.settings.belo_oauth_discovery_url,
            token_file=None,
            headless=True,
            allow_env_tokens=False,
            transport=self._transport,
        )
        try:
            tokens = await client.finish_web_oauth(
                code=code,
                redirect_uri=state_row["redirect_uri"],
                client_id=state_row["client_id"],
                code_verifier=state_row["code_verifier"],
                token_endpoint=state_row["token_endpoint"],
            )
        finally:
            await client.close()

        await self.store.save_belo_connection(user_id, tokens)
        await self.store.update_account(user_id, {"mode": "belo"})
        return {"user_id": user_id, "status": "connected"}

    async def connect(self, user_id: str, belotag: Optional[str] = None) -> tuple[dict[str, Any], dict[str, Any]]:
        acc = await self.store.ensure_seeded(user_id)
        tag = belotag if belotag is not None else acc.get("belotag")
        client, bridge = await self._open_bridge(user_id)
        try:
            b_acc = await bridge.get_account(belotag=tag)
            b_prof = await bridge.get_profile(rate_override=str(b_acc.rate))
        except BeloToolError as exc:
            raise _translate_belo_tool_error(exc) from exc
        finally:
            await client.close()

        updated = await self.store.update_account(
            user_id,
            {
                "pesos": b_acc.pesos,
                "dolares": b_acc.dolares,
                "rendimiento": b_acc.rendimiento,
                "rate": b_acc.rate,
                "mode": "belo",
                "belotag": tag,
                "income": b_prof.income,
                "income_every": b_prof.income_every,
                "spend": b_prof.spend,
            },
        )
        return updated, b_prof.to_dict()

    async def disconnect(self, user_id: str) -> dict[str, Any]:
        acc = await self.store.ensure_seeded(user_id)
        await self.store.delete_belo_connection(user_id)
        # Modos: demo (cuenta de ejemplo) · live (registrada, sin belo) · belo.
        # Una cuenta registrada vuelve a live; la anónima de ejemplo, a demo.
        back_to = "live" if acc.get("username") else "demo"
        return await self.store.update_account(user_id, {"mode": back_to, "belotag": None})

    async def sync_account(self, user_id: str, acc_row: dict[str, Any]) -> dict[str, Any]:
        client, bridge = await self._open_bridge(user_id)
        try:
            b_acc = await bridge.get_account(belotag=acc_row.get("belotag"))
        except BeloToolError as exc:
            raise _translate_belo_tool_error(exc) from exc
        finally:
            await client.close()

        return await self.store.update_account(
            user_id,
            {
                "pesos": b_acc.pesos,
                "dolares": b_acc.dolares,
                "rendimiento": b_acc.rendimiento,
                "rate": b_acc.rate,
                "mode": "belo",
            },
        )

    async def sync_profile(self, user_id: str, acc_row: dict[str, Any]) -> dict[str, Any]:
        client, bridge = await self._open_bridge(user_id)
        try:
            b_prof = await bridge.get_profile(rate_override=str(acc_row.get("rate") or self.settings.belo_default_rate))
        except BeloToolError as exc:
            raise _translate_belo_tool_error(exc) from exc
        finally:
            await client.close()

        return await self.store.update_account(
            user_id,
            {
                "income": b_prof.income,
                "income_every": b_prof.income_every,
                "spend": b_prof.spend,
                "rate": b_prof.rate,
            },
        )

    async def sync_and_evaluate(self, user_id: str) -> dict[str, Any]:
        """
        Sincroniza cuenta y perfil desde belo MCP y ejecuta el BeloAgent
        (con DeepSeek tool-calling si hay key, o evaluador determinista).
        """
        acc = await self.store.ensure_seeded(user_id)
        plan_row = await self.store.get_active_plan_row(user_id)
        pending_rows = await self.store.list_proposal_rows(user_id, status_filter="pending")
        recent_history = await self.store.list_history_rows(user_id)
        conn = await self.store.get_belo_connection(user_id)
        last_tx_id = conn.get("last_synced_tx_id") if conn else None

        rule = _rule_from_plan_row(plan_row) if plan_row is not None else None
        paused = bool(plan_row["paused"]) if plan_row is not None else False

        client, bridge = await self._open_bridge(user_id)
        try:
            b_acc = await bridge.get_account(belotag=acc.get("belotag"))
            b_prof = await bridge.get_profile(rate_override=str(b_acc.rate))
            updated_acc = await self.store.update_account(
                user_id,
                {
                    "pesos": b_acc.pesos,
                    "dolares": b_acc.dolares,
                    "rendimiento": b_acc.rendimiento,
                    "rate": b_acc.rate,
                    "mode": "belo",
                    "income": b_prof.income,
                    "income_every": b_prof.income_every,
                    "spend": b_prof.spend,
                },
            )
            agent_res = await self._agent.analyze(
                client=client,
                bridge=bridge,
                rule=rule,
                paused=paused,
                goal_saved=float(updated_acc.get("goal_saved", 0)),
                pending_count=len(pending_rows),
                last_synced_tx_id=last_tx_id,
                pesos_usd=b_acc.pesos,
                dolares_usd=b_acc.dolares,
                rate=b_acc.rate,
                recent_history=recent_history,
            )
        except BeloToolError as exc:
            raise _translate_belo_tool_error(exc) from exc
        finally:
            await client.close()

        proposals_created = 0
        if agent_res.proposal is not None and plan_row is not None:
            await self.store.create_proposal(user_id, agent_res.proposal, plan_id=plan_row["id"])
            if agent_res.synced_tx_id:
                await self.store.save_belo_connection(user_id, {"last_synced_tx_id": agent_res.synced_tx_id})
            proposals_created = 1

        return {
            "account": updated_acc,
            "profile": b_prof.to_dict(),
            "proposals_created": proposals_created,
            "proposal": agent_res.proposal,
            "decision": agent_res.decision,
            "message": agent_res.message,
            "agent_used": agent_res.agent_used,
            "tools_used": agent_res.tools_used,
        }

    async def _build_account_context(
        self,
        user_id: str,
        acc: dict[str, Any],
        plan_row: dict[str, Any] | None,
    ) -> dict[str, Any]:
        pending_rows = await self.store.list_proposal_rows(user_id, status_filter="pending")
        recent_history = await self.store.list_history_rows(user_id)
        return {
            "income": float(acc.get("income", 0)),
            "income_every": str(acc.get("income_every", "una vez por mes")),
            "spend": float(acc.get("spend", 0)),
            "goal_saved": float(acc.get("goal_saved", 0)),
            "pending_count": len(pending_rows),
            "belotag": acc.get("belotag") or (SIMULATED_BELOTAG if acc.get("mode", "demo") == "demo" else None),
            "username": acc.get("username"),
            "active_plan_since": plan_row.get("since_label") if plan_row else None,
            "recent_history": [
                {"day": h.get("day_label"), "title": h.get("title"), "status": h.get("status")}
                for h in recent_history[:5]
            ],
        }

    async def analyze_with_agent(self, user_id: str) -> dict[str, Any]:
        """Ejecuta el agente sobre la cuenta del usuario (belo conectado o simulado en demo)."""
        acc = await self.store.ensure_seeded(user_id)
        _, source = await self._resolve_token_source(user_id)
        if source != "none":
            res = await self.sync_and_evaluate(user_id)
            return {
                "decision": res["decision"],
                "message": res["message"],
                "proposals_created": res["proposals_created"],
                "proposal": res["proposal"],
                "agent_used": res["agent_used"],
                "tools_used": res["tools_used"],
            }

        mode = str(acc.get("mode") or "demo")
        if mode != "demo":
            return {
                "decision": "wait",
                "message": "Todavía no conectaste tu cuenta de belo. Conectala desde /belo para analizar movimientos reales.",
                "proposals_created": 0,
                "proposal": None,
                "agent_used": False,
                "tools_used": [],
            }

        plan_row = await self.store.get_active_plan_row(user_id)
        pending_rows = await self.store.list_proposal_rows(user_id, status_filter="pending")
        recent_history = await self.store.list_history_rows(user_id)
        rule = _rule_from_plan_row(plan_row) if plan_row is not None else None
        paused = bool(plan_row["paused"]) if plan_row is not None else False

        sim_client = SimulatedBeloMCPClient()
        sim_bridge = BeloRamasBridge(
            BeloTools(sim_client),
            default_rate=Decimal(str(self.settings.belo_default_rate)),
        )
        agent_res = await self._agent.analyze(
            client=sim_client,  # type: ignore[arg-type]
            bridge=sim_bridge,
            rule=rule,
            paused=paused,
            goal_saved=float(acc.get("goal_saved", 0)),
            pending_count=len(pending_rows),
            last_synced_tx_id=None,
            pesos_usd=float(acc["pesos"]),
            dolares_usd=float(acc["dolares"]),
            rate=float(acc["rate"]),
            recent_history=recent_history,
            data_source="simulada (cuenta demo / Belo simulado)",
        )
        proposals_created = 0
        if agent_res.proposal is not None and plan_row is not None:
            await self.store.create_proposal(user_id, agent_res.proposal, plan_id=plan_row["id"])
            proposals_created = 1

        return {
            "decision": agent_res.decision,
            "message": agent_res.message,
            "proposals_created": proposals_created,
            "proposal": agent_res.proposal,
            "agent_used": agent_res.agent_used,
            "tools_used": agent_res.tools_used,
        }

    async def ask_agent(
        self,
        user_id: str,
        question: str,
        *,
        history: list[dict[str, str]] | None = None,
        screen_context: str | None = None,
    ) -> dict[str, Any]:
        """Consulta al agente en modos demo, live o belo sin requerir OAuth previo en demo/live."""
        acc = await self.store.ensure_seeded(user_id)
        plan_row = await self.store.get_active_plan_row(user_id)
        rule = _rule_from_plan_row(plan_row) if plan_row is not None else None
        paused = bool(plan_row["paused"]) if plan_row is not None else False
        mode = str(acc.get("mode") or "demo")
        account_context = await self._build_account_context(user_id, acc, plan_row)

        res = None
        belo_reconnect_needed = False

        if mode == "demo":
            # Cuenta simulada: siempre datos simulados, nunca se toca Belo
            # (aunque existan tokens BELO_* en el entorno o una conexión guardada).
            sim_client = SimulatedBeloMCPClient()
            sim_summary = get_simulated_belo_summary()
            account_summary = {
                "pesos": float(acc["pesos"]),
                "dolares": float(acc["dolares"]),
                "rendimiento": float(acc["rendimiento"]),
                "rate": float(acc["rate"]),
                "vaults_total_usd": sim_summary["vaults_total_usd"],
                "currencies_count": sim_summary["currencies_count"],
                "transactions_count": sim_summary["transactions_count"],
                "recent_movements": sim_summary["top_movements"][:5],
            }
            res = await self._agent.ask(
                client=sim_client,  # type: ignore[arg-type]
                question=question,
                rule=rule,
                paused=paused,
                account_summary=account_summary,
                history=history,
                screen_context=screen_context,
                mode="demo",
                account_context=account_context,
                data_source="simulada (cuenta demo / Belo simulado)",
            )
        else:
            _, source = await self._resolve_token_source(user_id)
            if source != "none":
                try:
                    client, bridge = await self._open_bridge(user_id)
                except HTTPException as exc:
                    # Token de Belo vencido o sin autorizar: el chat no se rompe,
                    # responde con los datos de Ramas y sugiere reconectar.
                    if exc.status_code != status.HTTP_401_UNAUTHORIZED:
                        raise
                    logger.warning("Belo sin autorización para %s; chat sin Belo", user_id)
                    belo_reconnect_needed = True
                else:
                    try:
                        b_acc = await bridge.get_account(belotag=acc.get("belotag"))
                        res = await self._agent.ask(
                            client=client,
                            question=question,
                            rule=rule,
                            paused=paused,
                            account_summary=b_acc.to_dict(),
                            history=history,
                            screen_context=screen_context,
                            mode=mode,
                            account_context=account_context,
                            data_source="en vivo (Belo conectado)",
                        )
                    except BeloToolError as exc:
                        raise _translate_belo_tool_error(exc) from exc
                    finally:
                        await client.close()

            if res is None:
                account_summary = {
                    "pesos": float(acc["pesos"]),
                    "dolares": float(acc["dolares"]),
                    "rendimiento": float(acc["rendimiento"]),
                    "rate": float(acc["rate"]),
                }
                res = await self._agent.ask(
                    client=None,
                    question=question,
                    rule=rule,
                    paused=paused,
                    account_summary=account_summary,
                    history=history,
                    screen_context=screen_context,
                    mode=mode,
                    account_context=account_context,
                    data_source="cuenta Ramas sin Belo conectado",
                )

        suggestions = list(res.suggestions)
        if belo_reconnect_needed:
            hint = "Reconectá tu cuenta belo"
            suggestions = [hint] + [x for x in suggestions if x != hint][:2]

        return {
            "reply": res.reply,
            "agent_used": res.agent_used,
            "mode": mode,
            "tools_used": res.tools_used,
            "actions": res.actions,
            "suggestions": suggestions,
        }

    async def run_cron_tick(self) -> dict[str, int]:
        """Recorre usuarios conectados en modo belo: vence propuestas y corre el agente."""
        user_ids = await self.store.list_belo_user_ids()
        now = utc_now()
        users_checked = 0
        proposals_expired = 0
        proposals_created = 0
        errors = 0

        for uid in user_ids:
            users_checked += 1
            try:
                pending_rows = await self.store.list_proposal_rows(uid, status_filter="pending")
                for row in pending_rows:
                    if now > _parse_dt(row["expires_at"]):
                        await self.store.update_proposal(
                            uid,
                            row["id"],
                            {"status": "expired", "decided_at": now.isoformat()},
                        )
                        action = str(row.get("action") or "")
                        action_low = f"{action[0].lower()}{action[1:]}" if action else action
                        lines = row.get("lines") or []
                        main_amt = next(
                            (float(l["amount"]) for l in lines if l.get("main")),
                            float(lines[0]["amount"]) if lines else 0.0,
                        )
                        await self.store.add_history_row({
                            "id": new_history_id(),
                            "user_id": uid,
                            "day_label": "Hoy",
                            "time_label": hhmm_now(now),
                            "title": f"Venció: {action_low}",
                            "sub": str(row.get("title") or ""),
                            "amount": main_amt,
                            "status": HistoryStatus.EXPIRED.value,
                            "icon": HistoryIcon.ESPERA.value,
                            "why": "Nadie la aprobó a tiempo, así que **no se movió plata**.",
                            "kv": [],
                            "tech": f"propuesta {row['id']} · vencida por cron",
                            "created_at": now.isoformat(),
                        })
                        proposals_expired += 1

                sync_res = await self.sync_and_evaluate(uid)
                proposals_created += int(sync_res.get("proposals_created", 0))
            except Exception:
                errors += 1

        return {
            "users_checked": users_checked,
            "proposals_expired": proposals_expired,
            "proposals_created": proposals_created,
            "errors": errors,
        }

    async def execute_proposal(
        self,
        user_id: str,
        proposal: Proposal,
        acc_row: dict[str, Any],
    ) -> dict[str, Any]:
        """Ejecuta una propuesta aprobada contra belo MCP usando BeloRamasBridge."""
        if proposal.d_rend > 0:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Las bóvedas de rendimiento son de solo lectura en belo MCP. Mové esos fondos desde la app de belo.",
            )

        if proposal.d_dolares > 0 and proposal.d_pesos < 0:
            swap_type = "BUY"
            quote_amount = f"{abs(proposal.d_dolares):.2f}"
        elif proposal.d_pesos > 0 and proposal.d_dolares < 0:
            swap_type = "SELL"
            quote_amount = f"{abs(proposal.d_dolares):.2f}"
        else:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Esta propuesta no corresponde a una conversión ejecutable en belo.",
            )

        client, bridge = await self._open_bridge(user_id)
        try:
            exec_res = await bridge.execute_approved_swap(
                pair_code="USDT/ARGt",
                quote_amount=quote_amount,
                quote_currency="USDT",
                swap_type=swap_type,
                expected_rate=str(proposal.rate),
                poll_interval=1.0,
                max_polls=12,
            )
            fresh_account = None
            if exec_res.status == "executed":
                try:
                    fresh_account = await bridge.get_account(belotag=acc_row.get("belotag"))
                except Exception:
                    fresh_account = None
        except BeloToolError as exc:
            raise _translate_belo_tool_error(exc) from exc
        finally:
            await client.close()

        return {
            "status": exec_res.status,
            "message": exec_res.message,
            "quote": exec_res.quote,
            "transaction": exec_res.transaction,
            "approval_url": exec_res.approval_url,
            "fresh_account": fresh_account,
        }
