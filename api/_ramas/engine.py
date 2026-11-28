from __future__ import annotations

import secrets
from datetime import datetime, timedelta, timezone
from typing import Any

from .money import ars, dots, money
from .schemas import (
    HistoryIcon,
    HistoryKV,
    HistoryStatus,
    PlanRule,
    Proposal,
    ProposalLine,
    RuleKind,
)

DEMO_RULE = PlanRule(kind=RuleKind.SAVE_PCT, value=30, limit=500, cushion=200000, goal=0)
PAST_DEMO_RULE = PlanRule(kind=RuleKind.SAVE_PCT, value=20, limit=500, cushion=200000, goal=0)


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def hhmm_now(now: datetime | None = None) -> str:
    dt = now or utc_now()
    return dt.strftime("%H:%M")


def new_proposal_id() -> str:
    return f"p_{secrets.token_hex(4)}"


def new_history_id() -> str:
    return f"h_{secrets.token_hex(4)}"


def build_save_proposal(
    *,
    amount_usd: float,
    rule: PlanRule,
    pesos_usd: float,
    rate: float,
    goal_saved: float,
    now: datetime | None = None,
) -> tuple[Proposal | None, int]:
    """Calcula y construye una propuesta de ahorro ante un cobro."""
    if rule.kind in (RuleKind.SAVE_PCT, RuleKind.SAVE_GOAL):
        wanted = amount_usd * rule.value / 100
    else:
        wanted = rule.value

    candidates = [wanted, rule.limit, pesos_usd - rule.cushion / rate]
    if rule.kind == RuleKind.SAVE_GOAL:
        candidates.append(rule.goal - goal_saved)

    saved = round(min(candidates))
    if saved <= 0:
        return None, 0

    verb = "Comprar" if rule.kind == RuleKind.BUY_MONTHLY else "Guardar"
    past = "Compraste" if rule.kind == RuleKind.BUY_MONTHLY else "Guardaste"
    rej = "compraste" if rule.kind == RuleKind.BUY_MONTHLY else "guardaste"
    title = f"Llegó tu cobro de {money(amount_usd)}"
    created = now or utc_now()

    proposal = Proposal(
        id=new_proposal_id(),
        title=title,
        action=f"{verb} {money(saved)} en dólares",
        done_title=f"{past} {money(saved)} en dólares",
        rejected_title=f"No {rej} {money(saved)}",
        lines=[
            ProposalLine(
                label="Queda en pesos",
                sub=f"unos {ars((amount_usd - saved) * rate)} para tus gastos",
                amount=amount_usd - saved,
                main=False,
            ),
            ProposalLine(
                label="Pasar a dólares",
                sub="lo que dice tu plan",
                amount=saved,
                main=True,
            ),
        ],
        reason=f"Tu plan dice: **{rule.rule_phrase}**.",
        rate=rate,
        expires_at=created + timedelta(hours=10),
        d_pesos=-saved,
        d_dolares=saved,
        d_rend=0,
    )
    return proposal, saved


def build_buy_on_rate_proposal(
    *,
    rule: PlanRule,
    pesos_usd: float,
    rate: float,
    now: datetime | None = None,
) -> tuple[Proposal | None, int]:
    buy = round(min((pesos_usd - rule.cushion / rate) * 0.3, rule.limit))
    if buy <= 0:
        return None, 0

    created = now or utc_now()
    proposal = Proposal(
        id=new_proposal_id(),
        title=f"El dólar bajó a {dots(rate)}",
        action=f"Comprar {money(buy)}",
        done_title=f"Compraste {money(buy)}",
        rejected_title=f"No compraste {money(buy)}",
        lines=[
            ProposalLine(
                label="Comprar dólares",
                sub=f"con unos {ars(buy * rate)} · lo que dice tu plan",
                amount=buy,
                main=True,
            ),
            ProposalLine(
                label="Quedan en pesos",
                sub="para tus gastos",
                amount=round(pesos_usd - buy, 2),
                main=False,
            ),
        ],
        reason=f"Tu plan dice: **{rule.rule_phrase}**. Hoy está a {dots(rate)}.",
        rate=rate,
        expires_at=created + timedelta(hours=2),
        d_pesos=-buy,
        d_dolares=buy,
        d_rend=0,
    )
    return proposal, buy


def build_convert_on_rate_proposal(
    *,
    rule: PlanRule,
    dolares_usd: float,
    rate: float,
    now: datetime | None = None,
) -> tuple[Proposal | None, int]:
    amount = round(min(dolares_usd * 0.25, rule.limit))
    if amount <= 0:
        return None, 0

    created = now or utc_now()
    proposal = Proposal(
        id=new_proposal_id(),
        title=f"El dólar bajó a {dots(rate)}",
        action=f"Pasar {money(amount)} a pesos",
        done_title=f"Pasaste {money(amount)} a pesos",
        rejected_title=f"No pasaste {money(amount)} a pesos",
        lines=[
            ProposalLine(
                label="Pasar a pesos",
                sub=f"unos {ars(amount * rate)} · lo que dice tu plan",
                amount=amount,
                main=True,
            ),
            ProposalLine(
                label="Quedan en dólares",
                sub="no se tocan",
                amount=round(dolares_usd - amount, 2),
                main=False,
            ),
        ],
        reason=f"Tu plan dice: **{rule.rule_phrase}**. Hoy está a {dots(rate)}.",
        rate=rate,
        expires_at=created + timedelta(hours=2),
        d_pesos=amount,
        d_dolares=-amount,
        d_rend=0,
    )
    return proposal, amount


def build_yield_idle_proposal(
    *,
    rule: PlanRule,
    dolares_usd: float,
    days: int,
    rate: float,
    now: datetime | None = None,
) -> tuple[Proposal | None, int]:
    amount = round(min(dolares_usd * 0.3, rule.limit))
    if amount <= 0:
        return None, 0

    created = now or utc_now()
    proposal = Proposal(
        id=new_proposal_id(),
        title=f"Tenés {money(dolares_usd)} sin usar hace {days} días",
        action=f"Poner a rendir {money(amount)}",
        done_title=f"Pusiste a rendir {money(amount)}",
        rejected_title=f"No pusiste a rendir {money(amount)}",
        lines=[
            ProposalLine(
                label="Pasar a rendimiento",
                sub="lo que dice tu plan",
                amount=amount,
                main=True,
            ),
            ProposalLine(
                label="Quedan en dólares",
                sub="disponibles",
                amount=round(dolares_usd - amount, 2),
                main=False,
            ),
        ],
        reason=f"Tu plan dice: **{rule.rule_phrase}**.",
        rate=rate,
        expires_at=created + timedelta(hours=24),
        d_pesos=0,
        d_dolares=-amount,
        d_rend=amount,
    )
    return proposal, amount


def build_replacement_proposal(
    old: Proposal,
    *,
    new_rate: float,
    now: datetime | None = None,
) -> Proposal:
    """Reconstruye una propuesta equivalente con la nueva cotización tras un cambio > 1 %."""
    created = now or utc_now()
    updated_lines: list[ProposalLine] = []
    for line in old.lines:
        sub = line.sub
        if "para tus gastos" in sub and line.label == "Queda en pesos":
            sub = f"unos {ars(line.amount * new_rate)} para tus gastos"
        elif line.label == "Comprar dólares":
            sub = f"con unos {ars(line.amount * new_rate)} · lo que dice tu plan"
        elif line.label == "Pasar a pesos":
            sub = f"unos {ars(line.amount * new_rate)} · lo que dice tu plan"
        updated_lines.append(
            ProposalLine(label=line.label, sub=sub, amount=line.amount, main=line.main)
        )

    return Proposal(
        id=new_proposal_id(),
        title=old.title,
        action=old.action,
        done_title=old.done_title,
        rejected_title=old.rejected_title,
        lines=updated_lines,
        reason=old.reason,
        rate=new_rate,
        expires_at=created + timedelta(hours=2),
        d_pesos=old.d_pesos,
        d_dolares=old.d_dolares,
        d_rend=old.d_rend,
    )


def initial_demo_history(user_id: str, now: datetime | None = None) -> list[dict[str, Any]]:
    base = now or utc_now()
    entries = [
        (
            base - timedelta(days=56),
            {
                "id": new_history_id(),
                "user_id": user_id,
                "day_label": "1 oct",
                "time_label": "21:10",
                "title": "Activaste tu plan",
                "sub": '"Guardar el 30 % de lo que cobro en dólares"',
                "amount": 0,
                "status": HistoryStatus.PLAN.value,
                "icon": HistoryIcon.PLAN.value,
                "why": "Antes de activarlo viste qué habría pasado: **+US$184 en 6 meses**. Podés pausarlo cuando quieras.",
                "kv": [
                    HistoryKV(key="Límite por movimiento", value="US$500").model_dump(),
                    HistoryKV(key="Nunca tocar", value="$200.000 en pesos").model_dump(),
                ],
                "tech": "plan v1 · regla validada",
            },
        ),
        (
            base - timedelta(days=54),
            {
                "id": new_history_id(),
                "user_id": user_id,
                "day_label": "3 oct",
                "time_label": "09:05",
                "title": "Guardaste US$360 en dólares",
                "sub": "De tu cobro de US$1.200",
                "amount": 360,
                "status": HistoryStatus.DONE.value,
                "icon": HistoryIcon.GUARDAR.value,
                "why": "Tu plan dice: **guardar el 30 % de cada cobro**.",
                "kv": [
                    HistoryKV(key="Aprobado por", value="Vos, 3 oct 09:05").model_dump(),
                    HistoryKV(key="Resultado", value="Listo en belo").model_dump(),
                ],
                "tech": "exchange.fx + transaction.approve · op 3c9d1aa",
            },
        ),
        (
            base - timedelta(days=42),
            {
                "id": new_history_id(),
                "user_id": user_id,
                "day_label": "15 oct",
                "time_label": "18:42",
                "title": "No pasaste US$200 a pesos",
                "sub": "El dólar bajó y tu plan lo propuso",
                "amount": 200,
                "status": HistoryStatus.REJECTED.value,
                "icon": HistoryIcon.NO.value,
                "why": 'Tu agente lo propuso porque **el dólar bajó de 1.250**. Vos dijiste **"Ahora no"**. No se movió plata.',
                "kv": [
                    HistoryKV(key="Cuánto", value="US$0 movidos").model_dump(),
                    HistoryKV(key="Decidido por", value="Vos, 15 oct 18:44").model_dump(),
                ],
                "tech": "propuesta p_52c1 · cancelada por el usuario",
            },
        ),
        (
            base - timedelta(days=24),
            {
                "id": new_history_id(),
                "user_id": user_id,
                "day_label": "3 nov",
                "time_label": "09:20",
                "title": "Guardaste US$360 en dólares",
                "sub": "De tu cobro de US$1.200",
                "amount": 360,
                "status": HistoryStatus.DONE.value,
                "icon": HistoryIcon.GUARDAR.value,
                "why": "Tu plan dice: **guardar el 30 % de cada cobro**.",
                "kv": [
                    HistoryKV(key="Cuánto", value="US$360 a dólares").model_dump(),
                    HistoryKV(key="Aprobado por", value="Vos, 3 nov 09:20").model_dump(),
                    HistoryKV(key="Resultado", value="Listo en belo").model_dump(),
                ],
                "tech": "exchange.fx + transaction.approve · op a1b2c3d",
            },
        ),
        (
            base - timedelta(days=17),
            {
                "id": new_history_id(),
                "user_id": user_id,
                "day_label": "10 nov",
                "time_label": "08:00",
                "title": "Ganaste por rendimiento",
                "sub": "Tus dólares guardados rindieron",
                "amount": 2.4,
                "status": HistoryStatus.DONE.value,
                "icon": HistoryIcon.REND.value,
                "why": "Tu plan dice: **poner a rendir lo que no uses en 7 días**. Tus US$360 pasaron una semana sin usarse.",
                "kv": [
                    HistoryKV(key="Cuánto", value="+US$2,40 este mes").model_dump(),
                    HistoryKV(key="Aprobado por", value="Vos, 10 nov 07:58").model_dump(),
                    HistoryKV(key="Resultado", value="Listo en belo").model_dump(),
                ],
                "tech": "account.yields + transaction.approve · op 9e41b02",
            },
        ),
    ]
    rows: list[dict[str, Any]] = []
    for ts, row in entries:
        row["created_at"] = ts.isoformat()
        rows.append(row)
    return rows
