from __future__ import annotations

from datetime import datetime, timezone
from enum import StrEnum
from typing import Any

from pydantic import BaseModel, ConfigDict, Field, field_serializer, field_validator

from .money import dots, money


class RuleKind(StrEnum):
    SAVE_PCT = "save_pct"
    SAVE_FIXED = "save_fixed"
    YIELD_IDLE = "yield_idle"
    CONVERT_ON_RATE = "convert_on_rate"
    BUY_ON_RATE = "buy_on_rate"
    BUY_MONTHLY = "buy_monthly"
    SAVE_GOAL = "save_goal"


class HistoryStatus(StrEnum):
    WAITING = "waiting"
    DONE = "done"
    REJECTED = "rejected"
    EXPIRED = "expired"
    PLAN = "plan"


class HistoryIcon(StrEnum):
    GUARDAR = "guardar"
    REND = "rend"
    NO = "no"
    ESPERA = "espera"
    PLAN = "plan"
    PESOS = "pesos"


def _clean_num(v: float | int) -> int | float:
    f = float(v)
    return int(f) if f.is_integer() else round(f, 2)


class PlanRule(BaseModel):
    model_config = ConfigDict(extra="ignore")

    kind: RuleKind
    value: float
    limit: float = 500
    cushion: float = 200000
    goal: float = 0

    @field_validator("value", "limit", "cushion", "goal", mode="before")
    @classmethod
    def _coerce_number(cls, v: Any) -> float:
        return float(v)

    @field_serializer("value", "limit", "cushion", "goal")
    def _serialize_number(self, v: float) -> int | float:
        return _clean_num(v)

    def canonical_dict(self) -> dict[str, Any]:
        return {
            "kind": self.kind.value,
            "value": _clean_num(self.value),
            "limit": _clean_num(self.limit),
            "cushion": _clean_num(self.cushion),
            "goal": _clean_num(self.goal if self.kind == RuleKind.SAVE_GOAL else 0),
        }

    @property
    def title(self) -> str:
        val = _clean_num(self.value)
        if self.kind == RuleKind.SAVE_PCT:
            return f"Guardar el {val} % de lo que cobro en dólares"
        if self.kind == RuleKind.SAVE_FIXED:
            return f"Guardar {money(val)} cada vez que me paguen"
        if self.kind == RuleKind.YIELD_IDLE:
            return f"Poner a rendir lo que no use en {val} días"
        if self.kind == RuleKind.CONVERT_ON_RATE:
            return f"Pasar a pesos si el dólar baja de {dots(val)}"
        if self.kind == RuleKind.BUY_ON_RATE:
            return f"Comprar dólares si baja de {dots(val)}"
        if self.kind == RuleKind.BUY_MONTHLY:
            return f"Comprar {money(val)} todos los meses"
        return f"Guardar el {val} % de cada cobro hasta juntar {money(self.goal)}"

    @property
    def rule_phrase(self) -> str:
        val = _clean_num(self.value)
        if self.kind == RuleKind.SAVE_PCT:
            return f"guardar el {val} % de cada cobro"
        if self.kind == RuleKind.SAVE_FIXED:
            return f"guardar {money(val)} de cada cobro"
        if self.kind == RuleKind.YIELD_IDLE:
            return f"poner a rendir lo que no uses en {val} días"
        if self.kind == RuleKind.CONVERT_ON_RATE:
            return f"pasar a pesos si el dólar baja de {dots(val)}"
        if self.kind == RuleKind.BUY_ON_RATE:
            return f"comprar dólares si baja de {dots(val)}"
        if self.kind == RuleKind.BUY_MONTHLY:
            return f"comprar {money(val)} todos los meses"
        return f"guardar el {val} % de cada cobro hasta juntar {money(self.goal)}"

    @property
    def warning(self) -> str | None:
        if self.kind in (RuleKind.SAVE_PCT, RuleKind.SAVE_GOAL):
            move = 1200 * self.value / 100
        elif self.kind in (RuleKind.SAVE_FIXED, RuleKind.BUY_MONTHLY):
            move = self.value
        else:
            move = 0
        if move <= self.limit:
            return None
        return (
            f"Con un cobro de US$1.200 moverías {money(move)}, más que tu límite "
            f"de {money(self.limit)}. Tu agente propondrá como máximo {money(self.limit)}."
        )


class HealthResponse(BaseModel):
    ok: bool = True
    version: str
    mode: str


class AccountSummary(BaseModel):
    pesos: float
    dolares: float
    rendimiento: float
    rate: float

    @field_serializer("pesos", "dolares", "rendimiento", "rate")
    def _ser(self, v: float) -> int | float:
        return _clean_num(v)


class AccountResponse(AccountSummary):
    mode: str = "demo"
    belotag: str | None = None
    username: str | None = None


class UsernameAvailabilityResponse(BaseModel):
    username: str
    available: bool
    reason: str | None = None


class ProfileResponse(BaseModel):
    income: float
    income_every: str
    spend: float
    rate: float

    @field_serializer("income", "spend", "rate")
    def _ser(self, v: float) -> int | float:
        return _clean_num(v)


class ProposalLine(BaseModel):
    label: str
    sub: str
    amount: float
    main: bool

    @field_serializer("amount")
    def _ser(self, v: float) -> int | float:
        return _clean_num(v)


class Proposal(BaseModel):
    id: str
    title: str
    action: str
    done_title: str
    rejected_title: str
    lines: list[ProposalLine]
    reason: str
    rate: float
    expires_at: datetime
    d_pesos: float = 0
    d_dolares: float = 0
    d_rend: float = 0

    @field_serializer("rate", "d_pesos", "d_dolares", "d_rend")
    def _ser_num(self, v: float) -> int | float:
        return _clean_num(v)

    @field_serializer("expires_at")
    def _ser_dt(self, dt: datetime) -> str:
        utc = dt.astimezone(timezone.utc) if dt.tzinfo else dt.replace(tzinfo=timezone.utc)
        return utc.strftime("%Y-%m-%dT%H:%M:%SZ")


class ProposalsResponse(BaseModel):
    proposals: list[Proposal]


class ApproveProposalRequest(BaseModel):
    idempotency_key: str = Field(..., min_length=1, max_length=128)


class ApproveProposalResponse(BaseModel):
    status: str = "executed"
    message: str
    account: AccountSummary


class RejectProposalResponse(BaseModel):
    status: str = "rejected"
    message: str


class HistoryKV(BaseModel):
    key: str
    value: str


class HistoryItem(BaseModel):
    id: str
    day: str
    time: str
    title: str
    sub: str
    amount: float
    status: HistoryStatus
    icon: HistoryIcon
    why: str
    kv: list[HistoryKV] = Field(default_factory=list)
    tech: str = "demo"

    @field_serializer("amount")
    def _ser_amount(self, v: float) -> int | float:
        return _clean_num(v)


class HistoryResponse(BaseModel):
    items: list[HistoryItem]


class InterpretRequest(BaseModel):
    text: str = Field(..., min_length=1, max_length=400)
    context: str | None = Field(default=None, max_length=400)


class InterpretResponse(BaseModel):
    understood: bool
    rule: PlanRule | None = None
    warnings: list[str] = Field(default_factory=list)
    reason: str | None = None
    ask: str | None = None
    suggestions: list[str] = Field(default_factory=list)


class GoalInterpretRequest(BaseModel):
    text: str = Field(..., min_length=1, max_length=280)


class GoalOptionSchema(BaseModel):
    name: str
    detail: str
    rule: PlanRule


class GoalInterpretResponse(BaseModel):
    understood: bool = True
    goal_label: str
    amount_usd: int
    months: int
    summary: str | None = None
    warning: str | None = None
    ask: str | None = None
    options: list[GoalOptionSchema] = Field(default_factory=list)
    used_ai: bool = False


class SimulateRequest(BaseModel):
    rule: PlanRule


class ScenarioItem(BaseModel):
    label: str
    delta: int


class SimulationMonth(BaseModel):
    """Qué pasó un mes: cotización, qué hizo el plan y cómo le fue."""

    month: str
    rate: int  # cotización promedio usada para operar (pesos por dólar)
    rate_close: int  # cotización al cierre (para valuar)
    rate_change_pct: float  # cambio del cierre vs el mes anterior
    action: str | None = None  # qué hizo el plan (None = no movió plata)
    usd_moved: int = 0
    delta: int = 0  # cuánto sumó/restó ese mes frente a "lo que hiciste"
    note: str = ""  # explicación en simple


class SimulateResponse(BaseModel):
    simulation_hash: str
    months: list[str]
    hecho: list[int]
    con_plan: list[int]
    scenarios: list[ScenarioItem]
    baseline_label: str = "Lo que hiciste"
    data_source: str = "Cuenta de ejemplo · jun–nov"
    rate_source: str = "Dólar MEP · jun–nov"
    # Detalle con cotizaciones reales (para la gráfica y la explicación).
    rates: list[int] = Field(default_factory=list)
    detail: list[SimulationMonth] = Field(default_factory=list)
    summary: str = ""
    insights: list[str] = Field(default_factory=list)
    usd_moved: int = 0
    active_months: int = 0


class ActivatePlanRequest(BaseModel):
    rule: PlanRule
    simulation_hash: str = Field(..., min_length=1)


class ActivePlan(BaseModel):
    rule: PlanRule
    since: str
    paused: bool = False


class ActivePlanResponse(BaseModel):
    plan: ActivePlan | None


class PastPlan(BaseModel):
    rule: PlanRule
    since: str
    until: str


class PastPlansResponse(BaseModel):
    past_plans: list[PastPlan]


class PausePlanRequest(BaseModel):
    paused: bool


class IncomeEventRequest(BaseModel):
    amount_usd: float = Field(..., gt=0)


class IncomeEventResponse(BaseModel):
    message: str
    proposals_created: int


class RateEventRequest(BaseModel):
    delta_pct: float = Field(..., gt=-0.95, lt=5.0)


class RateEventResponse(BaseModel):
    message: str
    rate: int | float
    proposals_created: int


class TickEventRequest(BaseModel):
    days: int = Field(..., ge=1, le=365)


class TickEventResponse(BaseModel):
    message: str
    proposals_expired: int
    proposals_created: int


class ResetDemoResponse(BaseModel):
    ok: bool = True


class BeloConnectRequest(BaseModel):
    belotag: str | None = Field(default=None, max_length=64)


class BeloStatusResponse(BaseModel):
    connected: bool
    mode: str
    belotag: str | None = None
    has_tokens: bool
    token_source: str


class BeloConnectResponse(BaseModel):
    status: str = "connected"
    account: AccountResponse
    profile: ProfileResponse


class BeloDisconnectResponse(BaseModel):
    status: str = "disconnected"
    mode: str = "demo"


class AgentToolTrace(BaseModel):
    tool: str
    ok: bool = True
    summary: str


class BeloSyncResponse(BaseModel):
    account: AccountResponse
    profile: ProfileResponse
    proposals_created: int = 0
    message: str
    agent_used: bool = False
    tools_used: list[AgentToolTrace] = Field(default_factory=list)


class BeloOAuthStartResponse(BaseModel):
    auth_url: str
    state: str


class ChatMessage(BaseModel):
    role: str = Field(..., pattern="^(user|assistant)$")
    content: str = Field(..., min_length=1, max_length=2000)


class AgentAction(BaseModel):
    label: str
    kind: str
    payload: dict[str, Any] = Field(default_factory=dict)


class AgentAskRequest(BaseModel):
    question: str = Field(..., min_length=1, max_length=1000)
    history: list[ChatMessage] = Field(default_factory=list, max_length=20)
    screen_context: str | None = Field(default=None, max_length=120)


class AgentAskResponse(BaseModel):
    reply: str
    agent_used: bool = False
    mode: str = "demo"
    tools_used: list[AgentToolTrace] = Field(default_factory=list)
    actions: list[AgentAction] = Field(default_factory=list)
    suggestions: list[str] = Field(default_factory=list)


class AgentAnalyzeResponse(BaseModel):
    decision: str
    message: str
    proposals_created: int = 0
    proposal: Proposal | None = None
    agent_used: bool = False
    tools_used: list[AgentToolTrace] = Field(default_factory=list)


class CronTickResponse(BaseModel):
    ok: bool = True
    users_checked: int = 0
    proposals_expired: int = 0
    proposals_created: int = 0
    errors: int = 0
