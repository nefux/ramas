from __future__ import annotations

import hmac
import re
from urllib.parse import urlencode
from typing import Annotated

from fastapi import Depends, FastAPI, HTTPException, Query, Request, status
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import HTMLResponse, JSONResponse, RedirectResponse

from .auth import get_current_user_id
from .belo_service import BeloService
from .config import Settings, get_settings
from .engine import (
    build_buy_on_rate_proposal,
    build_convert_on_rate_proposal,
    build_replacement_proposal,
    build_save_proposal,
    build_yield_idle_proposal,
    hhmm_now,
    new_history_id,
    utc_now,
)
from .interpreter import interpret_goal, interpret_plan
from .money import ars, dots, money
from .schemas import (
    AccountResponse,
    AccountSummary,
    ActivatePlanRequest,
    ActivePlan,
    ActivePlanResponse,
    AgentAction,
    AgentAnalyzeResponse,
    AgentAskRequest,
    AgentAskResponse,
    AgentToolTrace,
    ApproveProposalRequest,
    ApproveProposalResponse,
    BeloConnectRequest,
    BeloConnectResponse,
    BeloDisconnectResponse,
    BeloOAuthStartResponse,
    BeloStatusResponse,
    BeloSyncResponse,
    CronTickResponse,
    GoalInterpretRequest,
    GoalInterpretResponse,
    HealthResponse,
    HistoryIcon,
    HistoryKV,
    HistoryResponse,
    HistoryStatus,
    IncomeEventRequest,
    IncomeEventResponse,
    InterpretRequest,
    InterpretResponse,
    PastPlan,
    PastPlansResponse,
    PausePlanRequest,
    ProfileResponse,
    Proposal,
    ProposalsResponse,
    RateEventRequest,
    RateEventResponse,
    RejectProposalResponse,
    ResetDemoResponse,
    RuleKind,
    SimulateRequest,
    SimulateResponse,
    TickEventRequest,
    TickEventResponse,
    UsernameAvailabilityResponse,
)
from .simulator import compute_simulation_hash, simulate_plan
from .store import (
    Store,
    SupabaseStore,
    _history_from_row,
    _parse_dt,
    _proposal_from_row,
    _rule_from_plan_row,
)


def get_store(settings: Annotated[Settings, Depends(get_settings)]) -> Store:
    return SupabaseStore(settings)


def get_belo_service(
    settings: Annotated[Settings, Depends(get_settings)],
    store: Annotated[Store, Depends(get_store)],
) -> BeloService:
    return BeloService(settings=settings, store=store)


UserId = Annotated[str, Depends(get_current_user_id)]
StoreDep = Annotated[Store, Depends(get_store)]
SettingsDep = Annotated[Settings, Depends(get_settings)]
BeloDep = Annotated[BeloService, Depends(get_belo_service)]


def _proposal_amount(proposal: Proposal) -> float:
    for line in proposal.lines:
        if line.main:
            return float(line.amount)
    return float(proposal.lines[0].amount) if proposal.lines else 0.0


def _lowercase_first(text: str) -> str:
    return f"{text[0].lower()}{text[1:]}" if text else text


_USERNAME_RE = re.compile(r"^[a-z0-9_]{3,20}$")


def _app_url(request: Request, cfg: Settings) -> str:
    """Dónde está la app web: APP_PUBLIC_URL, o BELO_PUBLIC_BASE_URL (mismo
    dominio en Vercel), o el host del pedido."""
    base = cfg.app_public_url or cfg.belo_public_base_url or str(request.base_url)
    return base.rstrip("/")


def _require_demo_mode(acc: dict[str, object]) -> None:
    if acc.get("mode") != "demo":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Solo disponible en modo demo.",
        )


def create_app() -> FastAPI:
    settings = get_settings()
    app = FastAPI(
        title="Ramas API",
        version=settings.app_version,
        docs_url="/api/docs",
        openapi_url="/api/openapi.json",
    )

    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )

    @app.exception_handler(RequestValidationError)
    async def _validation_error_handler(_: Request, exc: RequestValidationError) -> JSONResponse:
        first = exc.errors()[0] if exc.errors() else {}
        loc = ".".join(str(p) for p in first.get("loc", []) if p != "body")
        msg = f"Datos inválidos en '{loc}'." if loc else "Los datos enviados no son válidos."
        return JSONResponse(status_code=status.HTTP_422_UNPROCESSABLE_ENTITY, content={"detail": msg})

    @app.exception_handler(Exception)
    async def _unhandled_error_handler(_: Request, __: Exception) -> JSONResponse:
        return JSONResponse(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            content={"detail": "Ocurrió un error inesperado. Intentá de nuevo en unos segundos."},
        )

    # ------------------------------------------------------------------
    # 3.0 Health Check y utilidades públicas de Auth (sin JWT)
    # ------------------------------------------------------------------
    @app.get("/api/health", response_model=HealthResponse, tags=["health"])
    async def health(cfg: SettingsDep) -> HealthResponse:
        return HealthResponse(ok=True, version=cfg.app_version, mode=cfg.app_mode)

    @app.get(
        "/api/auth/username-available",
        response_model=UsernameAvailabilityResponse,
        tags=["auth"],
    )
    async def check_username_available(
        store: StoreDep,
        username: str = Query(..., min_length=1, max_length=64),
    ) -> UsernameAvailabilityResponse:
        normalized = username.strip().lower()
        if not _USERNAME_RE.match(normalized):
            return UsernameAvailabilityResponse(
                username=normalized,
                available=False,
                reason="Usá entre 3 y 20 caracteres: letras minúsculas, números o guion bajo.",
            )
        if await store.is_username_taken(normalized):
            return UsernameAvailabilityResponse(
                username=normalized,
                available=False,
                reason="Ese nombre de usuario ya está en uso.",
            )
        return UsernameAvailabilityResponse(
            username=normalized,
            available=True,
            reason=None,
        )

    # ------------------------------------------------------------------
    # 3.2 Cuenta y 3.3 Perfil
    # ------------------------------------------------------------------
    @app.get("/api/account", response_model=AccountResponse, tags=["account"])
    async def get_account(
        user_id: UserId,
        store: StoreDep,
        cfg: SettingsDep,
        belo: BeloDep,
    ) -> AccountResponse:
        acc = await store.ensure_seeded(user_id)
        if acc.get("mode") == "belo" or cfg.app_mode == "belo":
            acc = await belo.sync_account(user_id, acc)
        return AccountResponse(
            pesos=float(acc["pesos"]),
            dolares=float(acc["dolares"]),
            rendimiento=float(acc["rendimiento"]),
            rate=float(acc["rate"]),
            mode=acc.get("mode", "demo"),
            belotag=acc.get("belotag"),
            username=acc.get("username"),
        )

    @app.get("/api/profile", response_model=ProfileResponse, tags=["account"])
    async def get_profile(
        user_id: UserId,
        store: StoreDep,
        cfg: SettingsDep,
        belo: BeloDep,
    ) -> ProfileResponse:
        acc = await store.ensure_seeded(user_id)
        if acc.get("mode") == "belo" or cfg.app_mode == "belo":
            acc = await belo.sync_profile(user_id, acc)
        return ProfileResponse(
            income=float(acc["income"]),
            income_every=str(acc["income_every"]),
            spend=float(acc["spend"]),
            rate=float(acc["rate"]),
        )

    # ------------------------------------------------------------------
    # 3.4 Interpretar texto libre y objetivos (DeepSeek + fallback)
    # ------------------------------------------------------------------
    @app.post("/api/plans/interpret", response_model=InterpretResponse, tags=["plans"])
    @app.post("/api/plans/translate", response_model=InterpretResponse, tags=["plans"], include_in_schema=False)
    async def interpret(
        body: InterpretRequest,
        _: UserId,
        cfg: SettingsDep,
    ) -> InterpretResponse:
        return await interpret_plan(body.text, cfg, context=body.context)

    @app.post("/api/goals/interpret", response_model=GoalInterpretResponse, tags=["plans"])
    async def interpret_goal_endpoint(
        body: GoalInterpretRequest,
        user_id: UserId,
        store: StoreDep,
        cfg: SettingsDep,
    ) -> GoalInterpretResponse:
        acc = await store.ensure_seeded(user_id)
        profile = {
            "income": float(acc["income"]),
            "income_every": str(acc["income_every"]),
            "spend": float(acc["spend"]),
            "rate": float(acc["rate"]),
        }
        return await interpret_goal(body.text, profile=profile, settings=cfg)

    # ------------------------------------------------------------------
    # 3.5 Simular y activar plan
    # ------------------------------------------------------------------
    @app.post("/api/plans/simulate", response_model=SimulateResponse, tags=["plans"])
    async def simulate(
        body: SimulateRequest,
        user_id: UserId,
        store: StoreDep,
    ) -> SimulateResponse:
        await store.ensure_seeded(user_id)
        result = simulate_plan(body.rule)
        await store.save_simulation(
            user_id=user_id,
            simulation_hash=result.simulation_hash,
            rule=body.rule,
            result=result.model_dump(),
        )
        return result

    @app.post("/api/plans/activate", response_model=ActivePlanResponse, tags=["plans"])
    async def activate(
        body: ActivatePlanRequest,
        user_id: UserId,
        store: StoreDep,
    ) -> ActivePlanResponse:
        await store.ensure_seeded(user_id)
        expected_hash = compute_simulation_hash(body.rule)
        if body.simulation_hash != expected_hash:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="El simulation_hash no corresponde a esta regla. Simulá el plan antes de activarlo.",
            )
        sim = await store.get_simulation(user_id, body.simulation_hash)
        if sim is None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Primero tenés que simular este plan antes de activarlo.",
            )

        plan_row = await store.activate_plan(user_id, body.rule, body.simulation_hash)
        await store.update_account(user_id, {"goal_saved": 0})
        now = utc_now()
        await store.add_history_row(
            {
                "id": new_history_id(),
                "user_id": user_id,
                "day_label": "Hoy",
                "time_label": hhmm_now(now),
                "title": "Activaste tu plan",
                "sub": f'"{body.rule.title}"',
                "amount": 0,
                "status": HistoryStatus.PLAN.value,
                "icon": HistoryIcon.PLAN.value,
                "why": "Tu agente propondrá movimientos según tu plan. **Nada se mueve sin tu OK.**",
                "kv": [
                    HistoryKV(key="Límite por movimiento", value=money(body.rule.limit)).model_dump(),
                    HistoryKV(key="Nunca tocar", value=f"{ars(body.rule.cushion)} en pesos").model_dump(),
                ],
                "tech": f"plan · {body.simulation_hash} · regla validada",
                "created_at": now.isoformat(),
            }
        )
        return ActivePlanResponse(
            plan=ActivePlan(
                rule=_rule_from_plan_row(plan_row),
                since=plan_row["since_label"],
                paused=bool(plan_row["paused"]),
            )
        )

    # ------------------------------------------------------------------
    # 3.6 Plan activo, ramas pasadas y pausa
    # ------------------------------------------------------------------
    @app.get("/api/plans/active", response_model=ActivePlanResponse, tags=["plans"])
    async def get_active_plan(user_id: UserId, store: StoreDep) -> ActivePlanResponse:
        await store.ensure_seeded(user_id)
        row = await store.get_active_plan_row(user_id)
        if row is None:
            return ActivePlanResponse(plan=None)
        return ActivePlanResponse(
            plan=ActivePlan(
                rule=_rule_from_plan_row(row),
                since=row["since_label"],
                paused=bool(row["paused"]),
            )
        )

    @app.get("/api/plans/past", response_model=PastPlansResponse, tags=["plans"])
    async def get_past_plans(user_id: UserId, store: StoreDep) -> PastPlansResponse:
        await store.ensure_seeded(user_id)
        rows = await store.list_past_plan_rows(user_id)
        return PastPlansResponse(
            past_plans=[
                PastPlan(
                    rule=_rule_from_plan_row(r),
                    since=r["since_label"],
                    until=r.get("until_label") or "hoy",
                )
                for r in rows
            ]
        )

    @app.post("/api/plans/active/pause", response_model=ActivePlanResponse, tags=["plans"])
    async def pause_active_plan(
        body: PausePlanRequest,
        user_id: UserId,
        store: StoreDep,
    ) -> ActivePlanResponse:
        await store.ensure_seeded(user_id)
        row = await store.get_active_plan_row(user_id)
        if row is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="No tenés un plan activo para pausar o reanudar.",
            )

        rule = _rule_from_plan_row(row)
        was_paused = bool(row["paused"])
        if was_paused != body.paused:
            row = await store.set_plan_paused(user_id, row["id"], body.paused)
            if body.paused:
                await store.cancel_pending_proposals(user_id)
            now = utc_now()
            await store.add_history_row(
                {
                    "id": new_history_id(),
                    "user_id": user_id,
                    "day_label": "Hoy",
                    "time_label": hhmm_now(now),
                    "title": "Pausaste tu plan" if body.paused else "Reanudaste tu plan",
                    "sub": f'"{rule.title}"',
                    "amount": 0,
                    "status": HistoryStatus.PLAN.value,
                    "icon": HistoryIcon.PLAN.value,
                    "why": (
                        "Mientras esté en pausa tu agente **no propone nada**."
                        if body.paused
                        else "Tu agente vuelve a proponer movimientos según tu plan."
                    ),
                    "kv": [],
                    "tech": "plan · pausado" if body.paused else "plan · reanudado",
                    "created_at": now.isoformat(),
                }
            )

        return ActivePlanResponse(
            plan=ActivePlan(
                rule=rule,
                since=row["since_label"],
                paused=bool(row["paused"]),
            )
        )

    # ------------------------------------------------------------------
    # 3.7 Propuestas (listar, detalle, aprobar, rechazar)
    # ------------------------------------------------------------------
    @app.get("/api/proposals", response_model=ProposalsResponse, tags=["proposals"])
    async def list_proposals(
        user_id: UserId,
        store: StoreDep,
        status_filter: str | None = Query(default="pending", alias="status"),
    ) -> ProposalsResponse:
        await store.ensure_seeded(user_id)
        rows = await store.list_proposal_rows(user_id, status_filter=status_filter)
        return ProposalsResponse(proposals=[_proposal_from_row(r) for r in rows])

    @app.get("/api/proposals/{proposal_id}", response_model=Proposal, tags=["proposals"])
    async def get_proposal(proposal_id: str, user_id: UserId, store: StoreDep) -> Proposal:
        await store.ensure_seeded(user_id)
        row = await store.get_proposal_row(user_id, proposal_id)
        if row is None or row["status"] != "pending":
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="No encontramos esa propuesta pendiente.",
            )
        return _proposal_from_row(row)

    @app.post(
        "/api/proposals/{proposal_id}/approve",
        response_model=ApproveProposalResponse,
        tags=["proposals"],
    )
    async def approve_proposal(
        proposal_id: str,
        body: ApproveProposalRequest,
        user_id: UserId,
        store: StoreDep,
        cfg: SettingsDep,
        belo: BeloDep,
    ) -> ApproveProposalResponse | JSONResponse:
        acc = await store.ensure_seeded(user_id)
        row = await store.get_proposal_row(user_id, proposal_id)
        if row is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="No encontramos esa propuesta.",
            )

        proposal = _proposal_from_row(row)

        # Idempotencia: mismo idempotency_key ya ejecutado
        if row["status"] == "executed" and row.get("idempotency_key") == body.idempotency_key:
            return ApproveProposalResponse(
                status="executed",
                message=f"Listo: {_lowercase_first(proposal.done_title)}.",
                account=AccountSummary(
                    pesos=float(acc["pesos"]),
                    dolares=float(acc["dolares"]),
                    rendimiento=float(acc["rendimiento"]),
                    rate=float(acc["rate"]),
                ),
            )

        if row["status"] == "expired":
            msg = "Esta propuesta venció. No se movió plata."
            return JSONResponse(
                status_code=status.HTTP_409_CONFLICT,
                content={"status": "expired", "message": msg, "detail": msg},
            )

        if row["status"] != "pending":
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Esta propuesta ya fue decidida.",
            )

        now = utc_now()
        # Verificar vencimiento
        if now > _parse_dt(row["expires_at"]):
            await store.update_proposal(
                user_id,
                proposal_id,
                {"status": "expired", "decided_at": now.isoformat()},
            )
            await store.add_history_row(
                {
                    "id": new_history_id(),
                    "user_id": user_id,
                    "day_label": "Hoy",
                    "time_label": hhmm_now(now),
                    "title": f"Venció: {_lowercase_first(proposal.action)}",
                    "sub": proposal.title,
                    "amount": _proposal_amount(proposal),
                    "status": HistoryStatus.EXPIRED.value,
                    "icon": HistoryIcon.ESPERA.value,
                    "why": "Nadie la aprobó a tiempo, así que **no se movió plata**.",
                    "kv": [],
                    "tech": f"propuesta {proposal.id} · vencida",
                    "created_at": now.isoformat(),
                }
            )
            msg = "Esta propuesta venció. No se movió plata."
            return JSONResponse(
                status_code=status.HTTP_409_CONFLICT,
                content={"status": "expired", "message": msg, "detail": msg},
            )

        is_belo_mode = acc.get("mode") == "belo" or cfg.app_mode == "belo"
        active_plan = await store.get_active_plan_row(user_id)
        new_goal_saved = float(acc.get("goal_saved", 0))
        if active_plan and active_plan["kind"] == RuleKind.SAVE_GOAL.value and proposal.d_dolares > 0:
            new_goal_saved = round(new_goal_saved + proposal.d_dolares, 2)

        if is_belo_mode:
            exec_res = await belo.execute_proposal(user_id, proposal, acc)
            if exec_res["status"] == "cancelled_rate_changed":
                live_quote = exec_res.get("quote")
                new_rate = (
                    float(live_quote.price)
                    if live_quote and getattr(live_quote, "price", None)
                    else float(acc["rate"])
                )
                replacement = build_replacement_proposal(proposal, new_rate=new_rate, now=now)
                await store.create_proposal(user_id, replacement, plan_id=row.get("plan_id"))
                await store.update_proposal(
                    user_id,
                    proposal_id,
                    {
                        "status": "cancelled",
                        "replacement_proposal_id": replacement.id,
                        "decided_at": now.isoformat(),
                    },
                )
                msg = "El precio del dólar cambió más de 1 %. Te preparé una propuesta nueva."
                return JSONResponse(
                    status_code=status.HTTP_409_CONFLICT,
                    content={
                        "status": "cancelled_rate_changed",
                        "message": msg,
                        "replacement_proposal_id": replacement.id,
                        "detail": msg,
                    },
                )

            if exec_res["status"] == "awaiting_approval":
                msg = "Aprobá la operación en la app de belo y volvé a tocar Aprobar."
                return JSONResponse(
                    status_code=status.HTTP_409_CONFLICT,
                    content={
                        "status": "awaiting_approval",
                        "message": msg,
                        "approval_url": exec_res.get("approval_url"),
                        "detail": msg,
                    },
                )

            if exec_res["status"] != "executed":
                raise HTTPException(
                    status_code=status.HTTP_502_BAD_GATEWAY,
                    detail=exec_res.get("message") or "belo no pudo completar la operación. No se movió plata.",
                )

            fresh = exec_res.get("fresh_account")
            if fresh is not None:
                acc_patch = {
                    "pesos": fresh.pesos,
                    "dolares": fresh.dolares,
                    "rendimiento": fresh.rendimiento,
                    "rate": fresh.rate,
                    "goal_saved": new_goal_saved,
                }
            else:
                acc_patch = {
                    "pesos": round(float(acc["pesos"]) + proposal.d_pesos, 2),
                    "dolares": round(float(acc["dolares"]) + proposal.d_dolares, 2),
                    "rendimiento": round(float(acc["rendimiento"]) + proposal.d_rend, 2),
                    "goal_saved": new_goal_saved,
                }
            updated_acc = await store.update_account(user_id, acc_patch)
            tx = exec_res.get("transaction")
            quote = exec_res.get("quote")
            tx_id = tx.id if tx else (quote.id if quote else proposal.id)
            tech_note = f"belo mcp · tx {tx_id}"
        else:
            # Verificar variación de cotización > 1 % (modo demo)
            current_rate = float(acc["rate"])
            if proposal.rate > 0 and abs(current_rate - proposal.rate) / proposal.rate > 0.01:
                replacement = build_replacement_proposal(proposal, new_rate=current_rate, now=now)
                await store.create_proposal(user_id, replacement, plan_id=row.get("plan_id"))
                await store.update_proposal(
                    user_id,
                    proposal_id,
                    {
                        "status": "cancelled",
                        "replacement_proposal_id": replacement.id,
                        "decided_at": now.isoformat(),
                    },
                )
                msg = "El precio del dólar cambió más de 1 %. Te preparé una propuesta nueva."
                return JSONResponse(
                    status_code=status.HTTP_409_CONFLICT,
                    content={
                        "status": "cancelled_rate_changed",
                        "message": msg,
                        "replacement_proposal_id": replacement.id,
                        "detail": msg,
                    },
                )

            new_pesos = round(float(acc["pesos"]) + proposal.d_pesos, 2)
            new_dolares = round(float(acc["dolares"]) + proposal.d_dolares, 2)
            new_rend = round(float(acc["rendimiento"]) + proposal.d_rend, 2)
            updated_acc = await store.update_account(
                user_id,
                {
                    "pesos": new_pesos,
                    "dolares": new_dolares,
                    "rendimiento": new_rend,
                    "goal_saved": new_goal_saved,
                },
            )
            tech_note = f"propuesta {proposal.id} · ejecutada (simulada)"

        await store.update_proposal(
            user_id,
            proposal_id,
            {
                "status": "executed",
                "idempotency_key": body.idempotency_key,
                "decided_at": now.isoformat(),
            },
        )

        icon = (
            HistoryIcon.REND
            if proposal.d_rend > 0
            else (HistoryIcon.PESOS if proposal.d_pesos > 0 else HistoryIcon.GUARDAR)
        )
        await store.add_history_row(
            {
                "id": new_history_id(),
                "user_id": user_id,
                "day_label": "Hoy",
                "time_label": hhmm_now(now),
                "title": proposal.done_title,
                "sub": proposal.title,
                "amount": _proposal_amount(proposal),
                "status": HistoryStatus.DONE.value,
                "icon": icon.value,
                "why": proposal.reason,
                "kv": [
                    HistoryKV(key="Aprobado por", value=f"Vos, hoy {hhmm_now(now)}").model_dump(),
                    HistoryKV(key="Cotización", value=dots(proposal.rate)).model_dump(),
                ],
                "tech": tech_note,
                "created_at": now.isoformat(),
            }
        )

        return ApproveProposalResponse(
            status="executed",
            message=f"Listo: {_lowercase_first(proposal.done_title)}.",
            account=AccountSummary(
                pesos=float(updated_acc["pesos"]),
                dolares=float(updated_acc["dolares"]),
                rendimiento=float(updated_acc["rendimiento"]),
                rate=float(updated_acc["rate"]),
            ),
        )

    @app.post(
        "/api/proposals/{proposal_id}/reject",
        response_model=RejectProposalResponse,
        tags=["proposals"],
    )
    async def reject_proposal(
        proposal_id: str,
        user_id: UserId,
        store: StoreDep,
    ) -> RejectProposalResponse:
        await store.ensure_seeded(user_id)
        row = await store.get_proposal_row(user_id, proposal_id)
        if row is None or row["status"] != "pending":
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="No encontramos esa propuesta pendiente.",
            )

        proposal = _proposal_from_row(row)
        now = utc_now()
        await store.update_proposal(
            user_id,
            proposal_id,
            {"status": "rejected", "decided_at": now.isoformat()},
        )
        await store.add_history_row(
            {
                "id": new_history_id(),
                "user_id": user_id,
                "day_label": "Hoy",
                "time_label": hhmm_now(now),
                "title": proposal.rejected_title,
                "sub": proposal.title,
                "amount": _proposal_amount(proposal),
                "status": HistoryStatus.REJECTED.value,
                "icon": HistoryIcon.NO.value,
                "why": 'Dijiste **"Ahora no"**. No se movió plata.',
                "kv": [
                    HistoryKV(key="Decidido por", value=f"Vos, hoy {hhmm_now(now)}").model_dump(),
                ],
                "tech": f"propuesta {proposal.id} · cancelada por el usuario",
                "created_at": now.isoformat(),
            }
        )
        return RejectProposalResponse(
            status="rejected",
            message="No se movió plata. Queda anotado en tu historial.",
        )

    # ------------------------------------------------------------------
    # 3.8 Historial
    # ------------------------------------------------------------------
    @app.get("/api/history", response_model=HistoryResponse, tags=["history"])
    async def list_history(
        user_id: UserId,
        store: StoreDep,
        status_filter: str | None = Query(default=None, alias="status"),
    ) -> HistoryResponse:
        await store.ensure_seeded(user_id)
        rows = await store.list_history_rows(user_id, status_filter=status_filter)
        return HistoryResponse(items=[_history_from_row(r) for r in rows])

    # ------------------------------------------------------------------
    # 3.9 Simulador (eventos demo + reset)
    # ------------------------------------------------------------------
    @app.post("/api/events/income", response_model=IncomeEventResponse, tags=["events"])
    async def event_income(
        body: IncomeEventRequest,
        user_id: UserId,
        store: StoreDep,
    ) -> IncomeEventResponse:
        acc = await store.ensure_seeded(user_id)
        _require_demo_mode(acc)
        new_pesos = round(float(acc["pesos"]) + body.amount_usd, 2)
        acc = await store.update_account(user_id, {"pesos": new_pesos})

        title = f"Llegó tu cobro de {money(body.amount_usd)}"
        plan_row = await store.get_active_plan_row(user_id)
        if plan_row is None or plan_row["paused"]:
            reason = "No tenés un plan activo" if plan_row is None else "Tu plan está en pausa"
            return IncomeEventResponse(
                message=f"{title} a pesos. {reason}: no te propuso nada.",
                proposals_created=0,
            )

        rule = _rule_from_plan_row(plan_row)
        if rule.kind not in (
            RuleKind.SAVE_PCT,
            RuleKind.SAVE_FIXED,
            RuleKind.SAVE_GOAL,
            RuleKind.BUY_MONTHLY,
        ):
            return IncomeEventResponse(
                message=f"{title} a pesos. Tu plan no hace nada con cobros.",
                proposals_created=0,
            )

        goal_saved = float(acc.get("goal_saved", 0))
        if rule.kind == RuleKind.SAVE_GOAL and goal_saved >= rule.goal:
            return IncomeEventResponse(
                message=f"{title}. Ya llegaste a tu meta de {money(rule.goal)}: tu agente no aparta más.",
                proposals_created=0,
            )

        proposal, saved = build_save_proposal(
            amount_usd=body.amount_usd,
            rule=rule,
            pesos_usd=float(acc["pesos"]),
            rate=float(acc["rate"]),
            goal_saved=goal_saved,
        )
        if proposal is None or saved <= 0:
            return IncomeEventResponse(
                message=f"{title}. Tu colchón en pesos no deja guardar nada.",
                proposals_created=0,
            )

        await store.create_proposal(user_id, proposal, plan_id=plan_row["id"])
        return IncomeEventResponse(
            message=f"{title}. Tu agente te pide OK para guardar {money(saved)}.",
            proposals_created=1,
        )

    @app.post("/api/events/rate", response_model=RateEventResponse, tags=["events"])
    async def event_rate(
        body: RateEventRequest,
        user_id: UserId,
        store: StoreDep,
    ) -> RateEventResponse:
        acc = await store.ensure_seeded(user_id)
        _require_demo_mode(acc)
        new_rate = round(float(acc["rate"]) * (1 + body.delta_pct))
        acc = await store.update_account(user_id, {"rate": new_rate})

        verb = "bajó" if body.delta_pct < 0 else "subió"
        head = f"El dólar {verb} a {dots(new_rate)}."

        plan_row = await store.get_active_plan_row(user_id)
        if plan_row is None or plan_row["paused"]:
            return RateEventResponse(
                message=f"{head} Tu plan no reacciona a la cotización.",
                rate=new_rate,
                proposals_created=0,
            )

        rule = _rule_from_plan_row(plan_row)
        if rule.kind == RuleKind.BUY_ON_RATE:
            if new_rate >= rule.value:
                return RateEventResponse(
                    message=f"{head} Aún no baja de {dots(rule.value)}: tu agente espera.",
                    rate=new_rate,
                    proposals_created=0,
                )
            proposal, buy = build_buy_on_rate_proposal(
                rule=rule,
                pesos_usd=float(acc["pesos"]),
                rate=new_rate,
            )
            if proposal is None or buy <= 0:
                return RateEventResponse(
                    message=f"{head} Tu colchón en pesos no deja comprar.",
                    rate=new_rate,
                    proposals_created=0,
                )
            await store.create_proposal(user_id, proposal, plan_id=plan_row["id"])
            return RateEventResponse(
                message=f"{head} Tu agente te pide OK para comprar {money(buy)}.",
                rate=new_rate,
                proposals_created=1,
            )

        if rule.kind == RuleKind.CONVERT_ON_RATE:
            if new_rate >= rule.value:
                return RateEventResponse(
                    message=f"{head} Aún no baja de {dots(rule.value)}: tu agente espera.",
                    rate=new_rate,
                    proposals_created=0,
                )
            proposal, amount = build_convert_on_rate_proposal(
                rule=rule,
                dolares_usd=float(acc["dolares"]),
                rate=new_rate,
            )
            if proposal is None or amount <= 0:
                return RateEventResponse(
                    message=f"{head} No tenés dólares disponibles para pasar a pesos.",
                    rate=new_rate,
                    proposals_created=0,
                )
            await store.create_proposal(user_id, proposal, plan_id=plan_row["id"])
            return RateEventResponse(
                message=f"{head} Tu agente te pide OK para pasar {money(amount)} a pesos.",
                rate=new_rate,
                proposals_created=1,
            )

        return RateEventResponse(
            message=f"{head} Tu plan no reacciona a la cotización.",
            rate=new_rate,
            proposals_created=0,
        )

    @app.post("/api/events/tick", response_model=TickEventResponse, tags=["events"])
    async def event_tick(
        body: TickEventRequest,
        user_id: UserId,
        store: StoreDep,
    ) -> TickEventResponse:
        acc = await store.ensure_seeded(user_id)
        _require_demo_mode(acc)
        now = utc_now()
        notes: list[str] = []

        # 1. Vencer propuestas pendientes sin mover plata
        pending_rows = await store.list_proposal_rows(user_id, status_filter="pending")
        expired_count = 0
        for row in pending_rows:
            proposal = _proposal_from_row(row)
            await store.update_proposal(
                user_id,
                proposal.id,
                {"status": "expired", "decided_at": now.isoformat()},
            )
            await store.add_history_row(
                {
                    "id": new_history_id(),
                    "user_id": user_id,
                    "day_label": "Hoy",
                    "time_label": hhmm_now(now),
                    "title": f"Venció: {_lowercase_first(proposal.action)}",
                    "sub": proposal.title,
                    "amount": _proposal_amount(proposal),
                    "status": HistoryStatus.EXPIRED.value,
                    "icon": HistoryIcon.ESPERA.value,
                    "why": "Nadie la aprobó a tiempo, así que **no se movió plata**.",
                    "kv": [],
                    "tech": f"propuesta {proposal.id} · vencida",
                    "created_at": now.isoformat(),
                }
            )
            expired_count += 1
            notes.append("venció 1 propuesta sin mover plata")

        # 2. Acreditar rendimiento
        rend = float(acc["rendimiento"])
        if rend > 0:
            earned = round(rend * 0.004 * body.days / 7, 2)
            acc = await store.update_account(user_id, {"rendimiento": round(rend + earned, 2)})
            await store.add_history_row(
                {
                    "id": new_history_id(),
                    "user_id": user_id,
                    "day_label": "Hoy",
                    "time_label": hhmm_now(now),
                    "title": "Ganaste por rendimiento",
                    "sub": "Tu plata en rendimiento creció",
                    "amount": earned,
                    "status": HistoryStatus.DONE.value,
                    "icon": HistoryIcon.REND.value,
                    "why": f"En {body.days} días tu rendimiento generó **{money(earned, signed=True)}**.",
                    "kv": [],
                    "tech": "demo",
                    "created_at": now.isoformat(),
                }
            )
            notes.append(f"ganaste {money(earned, signed=True)} de rendimiento")

        # 3. Evaluar yield_idle
        created_count = 0
        plan_row = await store.get_active_plan_row(user_id)
        if plan_row is not None and not plan_row["paused"]:
            rule = _rule_from_plan_row(plan_row)
            dolares = float(acc["dolares"])
            if rule.kind == RuleKind.YIELD_IDLE and body.days >= rule.value and dolares > 0:
                proposal, amount = build_yield_idle_proposal(
                    rule=rule,
                    dolares_usd=dolares,
                    days=body.days,
                    rate=float(acc["rate"]),
                    now=now,
                )
                if proposal is not None and amount > 0:
                    await store.create_proposal(user_id, proposal, plan_id=plan_row["id"])
                    created_count += 1
                    notes.append(f"tu agente propone poner a rendir {money(amount)}")

        summary = ", ".join(notes) if notes else "nada nuevo"
        return TickEventResponse(
            message=f"Pasaron {body.days} días: {summary}.",
            proposals_expired=expired_count,
            proposals_created=created_count,
        )

    @app.post("/api/demo/reset", response_model=ResetDemoResponse, tags=["events"])
    async def reset_demo(user_id: UserId, store: StoreDep) -> ResetDemoResponse:
        acc = await store.ensure_seeded(user_id)
        _require_demo_mode(acc)
        await store.reset_demo(user_id)
        return ResetDemoResponse(ok=True)

    # ------------------------------------------------------------------
    # 4. Conexión real con belo MCP (status, OAuth web, sync)
    # ------------------------------------------------------------------
    @app.get("/api/belo/status", response_model=BeloStatusResponse, tags=["belo"])
    async def belo_status(
        user_id: UserId,
        store: StoreDep,
        belo: BeloDep,
    ) -> BeloStatusResponse:
        acc = await store.ensure_seeded(user_id)
        data = await belo.get_status(user_id, acc)
        return BeloStatusResponse(**data)

    @app.post("/api/belo/connect", response_model=BeloConnectResponse, tags=["belo"])
    async def belo_connect(
        body: BeloConnectRequest,
        user_id: UserId,
        belo: BeloDep,
    ) -> BeloConnectResponse:
        updated, prof = await belo.connect(user_id, belotag=body.belotag)
        return BeloConnectResponse(
            status="connected",
            account=AccountResponse(
                pesos=float(updated["pesos"]),
                dolares=float(updated["dolares"]),
                rendimiento=float(updated["rendimiento"]),
                rate=float(updated["rate"]),
                mode=updated.get("mode", "belo"),
                belotag=updated.get("belotag"),
                username=updated.get("username"),
            ),
            profile=ProfileResponse(**prof),
        )

    @app.post("/api/belo/disconnect", response_model=BeloDisconnectResponse, tags=["belo"])
    async def belo_disconnect(user_id: UserId, belo: BeloDep) -> BeloDisconnectResponse:
        updated = await belo.disconnect(user_id)
        return BeloDisconnectResponse(status="disconnected", mode=updated.get("mode", "demo"))

    @app.post("/api/belo/sync", response_model=BeloSyncResponse, tags=["belo"])
    async def belo_sync(user_id: UserId, belo: BeloDep) -> BeloSyncResponse:
        res = await belo.sync_and_evaluate(user_id)
        updated = res["account"]
        return BeloSyncResponse(
            account=AccountResponse(
                pesos=float(updated["pesos"]),
                dolares=float(updated["dolares"]),
                rendimiento=float(updated["rendimiento"]),
                rate=float(updated["rate"]),
                mode=updated.get("mode", "belo"),
                belotag=updated.get("belotag"),
                username=updated.get("username"),
            ),
            profile=ProfileResponse(**res["profile"]),
            proposals_created=res["proposals_created"],
            message=res["message"],
            agent_used=bool(res.get("agent_used")),
            tools_used=[AgentToolTrace(**t) for t in res.get("tools_used", [])],
        )

    @app.post("/api/agent/analyze", response_model=AgentAnalyzeResponse, tags=["agent"])
    async def agent_analyze(user_id: UserId, belo: BeloDep) -> AgentAnalyzeResponse:
        res = await belo.analyze_with_agent(user_id)
        return AgentAnalyzeResponse(
            decision=res["decision"],
            message=res["message"],
            proposals_created=res["proposals_created"],
            proposal=res["proposal"],
            agent_used=res["agent_used"],
            tools_used=[AgentToolTrace(**t) for t in res["tools_used"]],
        )

    @app.post("/api/agent/ask", response_model=AgentAskResponse, tags=["agent"])
    async def agent_ask(
        body: AgentAskRequest,
        user_id: UserId,
        belo: BeloDep,
    ) -> AgentAskResponse:
        history = [m.model_dump() for m in body.history]
        res = await belo.ask_agent(
            user_id,
            body.question,
            history=history,
            screen_context=body.screen_context,
        )
        return AgentAskResponse(
            reply=res["reply"],
            agent_used=res["agent_used"],
            mode=res.get("mode", "demo"),
            tools_used=[AgentToolTrace(**t) for t in res["tools_used"]],
            actions=[AgentAction(**a) for a in res.get("actions", [])],
            suggestions=list(res.get("suggestions", [])),
        )

    def _verify_cron_secret(request: Request, cfg: Settings) -> None:
        if not cfg.cron_secret:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="CRON_SECRET no configurado en el servidor.",
            )
        auth = request.headers.get("authorization", "")
        token = auth[7:].strip() if auth.lower().startswith("bearer ") else ""
        if not token:
            token = request.headers.get("x-cron-secret", "").strip()
        if not token or not hmac.compare_digest(token, cfg.cron_secret):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Autorización cron inválida.",
            )

    @app.post("/api/cron/agent-tick", response_model=CronTickResponse, tags=["agent"])
    @app.get("/api/cron/agent-tick", response_model=CronTickResponse, tags=["agent"], include_in_schema=False)
    async def cron_agent_tick(
        request: Request,
        cfg: SettingsDep,
        belo: BeloDep,
    ) -> CronTickResponse:
        _verify_cron_secret(request, cfg)
        res = await belo.run_cron_tick()
        return CronTickResponse(ok=True, **res)

    @app.get("/api/belo/oauth/start", response_model=BeloOAuthStartResponse, tags=["belo"])
    async def belo_oauth_start(
        request: Request,
        user_id: UserId,
        cfg: SettingsDep,
        belo: BeloDep,
    ) -> BeloOAuthStartResponse:
        if cfg.belo_public_base_url:
            redirect_uri = f"{cfg.belo_public_base_url.rstrip('/')}/api/belo/oauth/callback"
        else:
            redirect_uri = str(request.url_for("belo_oauth_callback"))
        data = await belo.start_web_oauth(user_id, redirect_uri=redirect_uri)
        return BeloOAuthStartResponse(**data)

    @app.get("/api/belo/oauth/callback", name="belo_oauth_callback", tags=["belo"])
    async def belo_oauth_callback(
        request: Request,
        cfg: SettingsDep,
        belo: BeloDep,
        code: str | None = None,
        state: str | None = None,
        error: str | None = None,
    ) -> RedirectResponse:
        # Vuelve a la app (pantalla /belo) en vez de dejar al usuario en una
        # página suelta. Nunca se refleja texto del query en HTML (evita XSS):
        # el motivo viaja como parámetro y la app lo muestra como texto.
        def back(estado: str, motivo: str | None = None) -> RedirectResponse:
            query = {"estado": estado}
            if motivo:
                query["motivo"] = motivo[:200]
            return RedirectResponse(
                url=f"{_app_url(request, cfg)}/#/belo?{urlencode(query)}",
                status_code=status.HTTP_303_SEE_OTHER,
            )

        if error:
            return back("error", "belo no autorizó la conexión.")
        if not code or not state:
            return back("error", "Faltan datos de la autorización. Probá de nuevo.")
        try:
            await belo.finish_web_oauth(code=code, state=state)
        except HTTPException as exc:
            return back("error", str(exc.detail))
        return back("conectado")

    return app


app = create_app()
