from __future__ import annotations

import hashlib
import json
import math

from .schemas import PlanRule, RuleKind, ScenarioItem, SimulateResponse

MONTHS = ["jun", "jul", "ago", "sep", "oct", "nov"]
HECHO = [1320, 1450, 1530, 1650, 1770, 1890]
BASE_30 = [42, 18, -12, 61, 35, 40]


def _clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, v))


def compute_simulation_hash(rule: PlanRule) -> str:
    canonical = json.dumps(rule.canonical_dict(), sort_keys=True, separators=(",", ":"))
    digest = hashlib.sha256(canonical.encode("utf-8")).hexdigest()[:8]
    return f"sim_{digest}"


def simulate_plan(rule: PlanRule) -> SimulateResponse:
    """Simula el plan sobre los últimos 6 meses (jun–nov) con los 7 RuleKind."""
    k = rule.kind
    v = float(rule.value)

    if k == RuleKind.SAVE_PCT:
        monthly = [d * v / 30 for d in BASE_30]
        raw_scenarios = [95 * v / 30, 22 * v / 30, -48 * v / 30]
    elif k == RuleKind.SAVE_FIXED:
        monthly = [d * v / 360 for d in BASE_30]
        raw_scenarios = [95 * v / 360, 22 * v / 360, -48 * v / 360]
    elif k == RuleKind.YIELD_IDLE:
        factor = _clamp(7 / max(v, 1), 0.5, 2.0)
        monthly = [d * factor for d in (6, 7, 7, 8, 8, 9)]
        raw_scenarios = [9 * factor, 9 * factor, 9 * factor]
    elif k == RuleKind.CONVERT_ON_RATE:
        factor = _clamp((v - 1100) / 150, 0.0, 2.0)
        monthly = [d * factor for d in (0, 0, -6, 0, 24, 0)]
        raw_scenarios = [d * factor for d in (-20, 0, 35)]
    elif k == RuleKind.BUY_ON_RATE:
        factor = _clamp((v - 1100) / 150, 0.0, 2.0)
        monthly = [d * factor for d in (0, 0, 25, 0, 18, 0)]
        raw_scenarios = [d * factor for d in (10, 0, 20)]
    elif k == RuleKind.BUY_MONTHLY:
        monthly = [d * v / 360 for d in BASE_30]
        raw_scenarios = [95 * v / 360, 22 * v / 360, -48 * v / 360]
    else:  # SAVE_GOAL
        per_month = 1200 * v / 100
        months_active = 0 if per_month <= 0 else math.ceil(float(rule.goal) / per_month)
        monthly = [BASE_30[i] * v / 30 if i < months_active else 0.0 for i in range(len(BASE_30))]
        scale = _clamp(months_active, 0, 3) / 3
        raw_scenarios = [d * v / 30 * scale for d in (95, 22, -48)]

    acc = 0
    con_plan: list[int] = []
    for i in range(len(MONTHS)):
        acc += round(monthly[i])
        con_plan.append(HECHO[i] + acc)

    scenarios = [
        ScenarioItem(label="El dólar sube 10 %", delta=round(raw_scenarios[0])),
        ScenarioItem(label="El dólar queda igual", delta=round(raw_scenarios[1])),
        ScenarioItem(label="El dólar baja 15 %", delta=round(raw_scenarios[2])),
    ]

    return SimulateResponse(
        simulation_hash=compute_simulation_hash(rule),
        months=list(MONTHS),
        hecho=list(HECHO),
        con_plan=con_plan,
        scenarios=scenarios,
    )
