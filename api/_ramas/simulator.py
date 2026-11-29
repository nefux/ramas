"""Simulador de planes con cotizaciones reales del dólar (jun–nov).

Cómo funciona (todo en números, sin IA):
- Cada mes entra el cobro (US$1.200, que llega en pesos) y se gastan unos US$840
  en pesos, a la cotización de ese mes.
- "Lo que hiciste": la plata que sobra queda en pesos, sin hacer nada.
- "Con este plan": la regla actúa a la cotización real de ese mes (compra dólares
  al cobrar, solo si el dólar bajó de cierto valor, pone a rendir, etc.), siempre
  respetando el límite por movimiento (US$) y el colchón que nunca se toca (pesos).
- Cada mes se valúa todo en dólares al cierre del mes. Así se ve por qué ganó o
  perdió: si el dólar sube, los dólares que compraste valen más que los pesos.

La respuesta trae además, mes a mes, qué hizo el plan, a qué cotización y qué
pasó con el dólar, para que la app lo explique en simple.
"""

from __future__ import annotations

import hashlib
import json
from dataclasses import dataclass, field

from .money import ars, dots, money
from .schemas import (
    PlanRule,
    RuleKind,
    ScenarioItem,
    SimulateResponse,
    SimulationMonth,
)

MONTHS = ["jun", "jul", "ago", "sep", "oct", "nov"]
MONTH_NAMES = ["junio", "julio", "agosto", "septiembre", "octubre", "noviembre"]

# Dólar MEP (pesos por dólar): promedio, mínimo y máximo del mes, y cierre.
RATE_AVG = [1165.0, 1225.0, 1205.0, 1290.0, 1255.0, 1275.0]
RATE_LOW = [1140.0, 1195.0, 1170.0, 1240.0, 1215.0, 1250.0]
RATE_HIGH = [1190.0, 1255.0, 1245.0, 1330.0, 1300.0, 1295.0]
RATE_CLOSE = [1180.0, 1240.0, 1190.0, 1310.0, 1240.0, 1280.0]
RATE_TODAY = RATE_CLOSE[-1]

INCOME_USD = 1200.0  # cobro mensual (llega en pesos)
SPEND_USD = 840.0  # gasto mensual (en pesos)
START_PESOS = 450_000.0  # lo que había en pesos a fin de mayo
START_DOLARES = 300.0  # y en dólares

# Rendimientos de belo usados por "poner a rendir" (tasa mensual simple).
PESOS_MONTHLY_YIELD = 0.345 / 12  # ARGt 34,5 % TNA
USD_MONTHLY_YIELD = 0.10 / 12  # USDT 10 % anual

# Datos que la app muestra como fuente.
DATA_SOURCE = "Cuenta de ejemplo · cobro US$1.200, gasto US$840 por mes"
RATE_SOURCE = "Dólar MEP mensual · jun–nov"


def compute_simulation_hash(rule: PlanRule) -> str:
    canonical = json.dumps(rule.canonical_dict(), sort_keys=True, separators=(",", ":"))
    digest = hashlib.sha256(canonical.encode("utf-8")).hexdigest()[:8]
    return f"sim_{digest}"


@dataclass
class _Wallet:
    pesos: float = START_PESOS
    dolares: float = START_DOLARES
    saved_toward_goal: float = 0.0
    log: list[str] = field(default_factory=list)

    def value(self, close: float) -> float:
        return self.dolares + self.pesos / close


def _buy_usd(w: _Wallet, usd: float, rate: float, rule: PlanRule) -> float:
    """Pasa pesos a dólares respetando el límite y el colchón. Devuelve US$ comprados."""
    usd = min(usd, float(rule.limit))
    available_pesos = max(0.0, w.pesos - float(rule.cushion))
    usd = min(usd, available_pesos / rate)
    if usd < 1:
        return 0.0
    w.pesos -= usd * rate
    w.dolares += usd
    return usd


def _sell_usd(w: _Wallet, usd: float, rate: float, rule: PlanRule) -> float:
    usd = min(usd, float(rule.limit), w.dolares)
    if usd < 1:
        return 0.0
    w.dolares -= usd
    w.pesos += usd * rate
    return usd


def _apply_rule(w: _Wallet, rule: PlanRule, rate: float, low: float) -> tuple[str | None, float]:
    """Aplica la regla en un mes (cotización promedio y mínima). Devuelve (qué hizo, US$ movidos)."""
    k, v = rule.kind, float(rule.value)

    if k == RuleKind.SAVE_PCT:
        usd = _buy_usd(w, INCOME_USD * v / 100, rate, rule)
        return (f"Guardaste {money(round(usd))} en dólares a {ars(rate)}" if usd else None), usd
    if k in (RuleKind.SAVE_FIXED, RuleKind.BUY_MONTHLY):
        usd = _buy_usd(w, v, rate, rule)
        return (f"Compraste {money(round(usd))} a {ars(rate)}" if usd else None), usd
    if k == RuleKind.SAVE_GOAL:
        missing = max(0.0, float(rule.goal) - w.saved_toward_goal)
        if missing <= 0:
            return "Meta cumplida: no apartó más", 0.0
        usd = _buy_usd(w, min(INCOME_USD * v / 100, missing), rate, rule)
        w.saved_toward_goal += usd
        return (f"Apartaste {money(round(usd))} para tu meta a {ars(rate)}" if usd else None), usd
    if k == RuleKind.BUY_ON_RATE:
        if low < v:
            price = min(v, rate)
            usd = _buy_usd(w, float(rule.limit), price, rule)
            return (f"El dólar bajó a {ars(low)}: compraste {money(round(usd))} a {ars(price)}" if usd else None), usd
        return None, 0.0
    if k == RuleKind.CONVERT_ON_RATE:
        if low < v:
            price = min(v, rate)
            usd = _sell_usd(w, float(rule.limit), price, rule)
            return (f"El dólar bajó a {ars(low)}: pasaste {money(round(usd))} a pesos a {ars(price)}" if usd else None), usd
        return None, 0.0
    if k == RuleKind.YIELD_IDLE:
        # Lo que no usás en v días rinde el resto del mes (más días = menos tiempo rindiendo).
        active = max(0.0, (30.0 - v) / 30.0)
        idle_pesos = max(0.0, w.pesos - SPEND_USD * rate * 0.5)
        gain_pesos = idle_pesos * PESOS_MONTHLY_YIELD * active
        gain_usd = w.dolares * USD_MONTHLY_YIELD * active
        w.pesos += gain_pesos
        w.dolares += gain_usd
        total = gain_pesos / rate + gain_usd
        return (f"Tu plata parada rindió {money(round(total))}" if total >= 1 else None), total
    return None, 0.0


def _run(rule: PlanRule | None, rates: list[float], lows: list[float], closes: list[float]) -> list[float]:
    """Corre el modelo sobre una serie y devuelve el valor en US$ al cierre de cada mes."""
    w = _Wallet()
    values = []
    for i, rate in enumerate(rates):
        w.pesos += INCOME_USD * rate
        if rule is not None:
            _apply_rule(w, rule, rate, lows[i])
        w.pesos -= SPEND_USD * rate
        values.append(w.value(closes[i]))
    return values


def simulate_plan(rule: PlanRule) -> SimulateResponse:
    """Simula el plan en los últimos 6 meses con la cotización real de cada mes."""
    base = _Wallet()
    plan = _Wallet()
    hecho: list[int] = []
    con_plan: list[int] = []
    months: list[SimulationMonth] = []
    usd_moved_total = 0.0
    active_months = 0
    prev_diff = 0.0

    for i, rate in enumerate(RATE_AVG):
        close = RATE_CLOSE[i]
        for w in (base, plan):
            w.pesos += INCOME_USD * rate
        action, usd = _apply_rule(plan, rule, rate, RATE_LOW[i])
        for w in (base, plan):
            w.pesos -= SPEND_USD * rate

        b_val, p_val = base.value(close), plan.value(close)
        hecho.append(round(b_val))
        con_plan.append(round(p_val))
        diff = p_val - b_val
        delta = diff - prev_diff
        prev_diff = diff
        if usd:
            usd_moved_total += usd
            active_months += 1

        change = 0.0 if i == 0 else (RATE_CLOSE[i] / RATE_CLOSE[i - 1] - 1) * 100
        months.append(
            SimulationMonth(
                month=MONTHS[i],
                rate=round(rate),
                rate_close=round(close),
                rate_change_pct=round(change, 1),
                action=action,
                usd_moved=round(usd),
                delta=round(delta),
                note=_month_note(rule, i, change, action, delta),
            )
        )

    ganancia = con_plan[-1] - hecho[-1]
    return SimulateResponse(
        simulation_hash=compute_simulation_hash(rule),
        months=list(MONTHS),
        hecho=hecho,
        con_plan=con_plan,
        scenarios=_scenarios(rule, ganancia),
        data_source=DATA_SOURCE,
        rate_source=RATE_SOURCE,
        rates=[round(r) for r in RATE_CLOSE],
        detail=months,
        summary=_summary(rule, ganancia, usd_moved_total, active_months),
        insights=_insights(rule, ganancia, usd_moved_total, active_months),
        usd_moved=round(usd_moved_total),
        active_months=active_months,
    )


def _month_note(rule: PlanRule, i: int, change: float, action: str | None, delta: float) -> str:
    """Una frase: qué pasó con el dólar ese mes y cómo le fue a tu plan."""
    name = MONTH_NAMES[i].capitalize()
    if i == 0:
        dollar = f"El dólar cerró en {ars(RATE_CLOSE[i])}"
    elif abs(change) < 0.5:
        dollar = f"El dólar casi no se movió ({ars(RATE_CLOSE[i])})"
    else:
        verb = "subió" if change > 0 else "bajó"
        dollar = f"El dólar {verb} {abs(change):.0f} % (a {ars(RATE_CLOSE[i])})"

    if action is None:
        if rule.kind in (RuleKind.BUY_ON_RATE, RuleKind.CONVERT_ON_RATE):
            what = f"nunca bajó de {ars(float(rule.value))}, así que tu plan no hizo nada"
        else:
            what = "tu plan no movió plata"
        return f"{name}: {dollar.lower()} y {what}."

    if abs(delta) < 1:
        effect = "Ese mes quedaste igual."
    elif delta > 0:
        effect = f"Ese mes tu plan sumó {money(round(delta))} frente a lo que hiciste."
    else:
        effect = f"Ese mes tu plan quedó {money(round(-delta))} abajo de lo que hiciste."
    return f"{name}: {dollar}. {action}. {effect}"


def _summary(rule: PlanRule, ganancia: float, usd_moved: float, active: int) -> str:
    first, last = RATE_CLOSE[0], RATE_CLOSE[-1]
    trend = (last / first - 1) * 100
    dollar = (
        f"el dólar pasó de {ars(first)} a {ars(last)} ({'+' if trend >= 0 else ''}{trend:.0f} %)"
    )
    if rule.kind == RuleKind.YIELD_IDLE:
        what = f"tu plata parada habría rendido unos {money(round(usd_moved))}"
    elif active == 0:
        return (
            f"En estos 6 meses {dollar} y tu plan nunca se habría activado: "
            "terminarías igual que con lo que hiciste."
        )
    elif rule.kind == RuleKind.CONVERT_ON_RATE:
        what = f"habrías pasado {money(round(usd_moved))} a pesos en {active} {'mes' if active == 1 else 'meses'}"
    else:
        what = f"habrías pasado {money(round(usd_moved))} a dólares en {active} {'mes' if active == 1 else 'meses'}"

    if abs(ganancia) < 1:
        result = "terminarías prácticamente igual que con lo que hiciste"
    elif ganancia > 0:
        result = f"hoy tendrías {money(round(ganancia))} más que con lo que hiciste"
    else:
        result = f"hoy tendrías {money(round(-ganancia))} menos que con lo que hiciste"
    if rule.kind == RuleKind.YIELD_IDLE:
        return f"Con este plan {what}: {result}."
    return f"Con este plan {what}. Como {dollar}, {result}."


def _insights(rule: PlanRule, ganancia: float, usd_moved: float, active: int) -> list[str]:
    """3 frases cortas: por qué ganó o perdió, qué tener en cuenta y el límite/colchón."""
    out: list[str] = []
    k = rule.kind
    lo, hi = min(RATE_LOW), max(RATE_HIGH)
    if k in (RuleKind.SAVE_PCT, RuleKind.SAVE_FIXED, RuleKind.BUY_MONTHLY, RuleKind.SAVE_GOAL):
        out.append(
            "Comprar todos los meses promedia la cotización: no adivinás cuándo es barato, "
            "pero los meses en que el dólar sube te protegen."
        )
        out.append(
            f"Lo que más sumó fue lo que compraste antes de las subidas (junio y agosto); "
            f"lo de septiembre lo compraste caro ({ars(RATE_AVG[3])})."
        )
    elif k == RuleKind.BUY_ON_RATE:
        if active == 0:
            out.append(
                f"En estos 6 meses el dólar se movió entre {ars(lo)} y {ars(hi)}: "
                f"con un umbral de {ars(float(rule.value))} tu plan nunca habría comprado."
            )
        elif active == len(MONTHS):
            out.append(
                f"El dólar estuvo por debajo de {ars(float(rule.value))} todos los meses: "
                "en la práctica es una compra mensual."
            )
        else:
            out.append(f"Compró solo en {active} de 6 meses, cuando el dólar bajó de {ars(float(rule.value))}.")
        out.append("Esperar a que baje puede salir mejor, pero si no baja te quedás sin comprar.")
    elif k == RuleKind.CONVERT_ON_RATE:
        out.append(
            "Pasar a pesos cuando el dólar baja suele salir caro si después rebota: "
            "en septiembre subió 10 % en un mes."
        )
        if active == 0:
            out.append(f"Con {ars(float(rule.value))} como umbral, no se habría activado nunca.")
    elif k == RuleKind.YIELD_IDLE:
        out.append(
            "Los pesos en belo rinden 34,5 % anual y los dólares 10 %: "
            "cuanto antes ponés a rendir lo que no usás, más gana."
        )
        out.append(f"Con {int(rule.value)} días sin usar, tu plata rinde el resto del mes.")

    out.append(
        f"Tu agente nunca mueve más de {money(rule.limit)} por vez ni toca los "
        f"{ars(rule.cushion)} de tu colchón en pesos."
    )
    return out[:3]


def _scenarios(rule: PlanRule, ganancia_hoy: int) -> list[ScenarioItem]:
    """Próximos 3 meses: el plan sigue igual y el dólar va a +10 %, igual o −15 %."""
    out = []
    for label, factor in (
        ("El dólar sube 10 %", 1.10),
        ("El dólar queda igual", 1.00),
        ("El dólar baja 15 %", 0.85),
    ):
        target = RATE_TODAY * factor
        future = [RATE_TODAY + (target - RATE_TODAY) * (j + 1) / 3 for j in range(3)]
        rates = [*RATE_AVG, *future]
        closes = [*RATE_CLOSE, *future]
        lows = [*RATE_LOW, *[r * 0.98 for r in future]]
        base = _run(None, rates, lows, closes)
        plan = _run(rule, rates, lows, closes)
        out.append(ScenarioItem(label=label, delta=round((plan[-1] - base[-1]) - ganancia_hoy)))
    return out


def rate_context() -> dict[str, float]:
    """Cotización de hoy y rango de los últimos 6 meses (para el intérprete)."""
    return {
        "today": RATE_TODAY,
        "low": min(RATE_LOW),
        "high": max(RATE_HIGH),
        "avg": round(sum(RATE_AVG) / len(RATE_AVG)),
    }


def rate_warnings(rule: PlanRule) -> list[str]:
    """Avisos en simple según la cotización real (umbrales que nunca se cumplen, etc.)."""
    ctx = rate_context()
    k, v = rule.kind, float(rule.value)
    out: list[str] = []
    if k in (RuleKind.BUY_ON_RATE, RuleKind.CONVERT_ON_RATE):
        if v <= ctx["low"]:
            out.append(
                f"En los últimos 6 meses el dólar nunca bajó de {ars(ctx['low'])} "
                f"(hoy está a {ars(ctx['today'])}): con {ars(v)} este plan no se habría activado."
            )
        elif v >= ctx["today"]:
            out.append(
                f"Hoy el dólar está a {ars(ctx['today'])}, por debajo de {ars(v)}: "
                "tu plan se activaría enseguida y casi todos los meses."
            )
        if k == RuleKind.CONVERT_ON_RATE:
            out.append("Ojo: pasar a pesos cuando el dólar baja suele salir caro si después rebota.")
    elif k in (RuleKind.SAVE_PCT, RuleKind.SAVE_GOAL):
        usd = INCOME_USD * v / 100
        out_pesos = usd * ctx["today"]
        if usd > float(rule.limit):
            out.append(
                f"El {dots(v)} % de tu cobro son {money(usd)} y tu límite es {money(rule.limit)}: "
                f"cada mes vas a pasar como máximo {money(rule.limit)}."
            )
        else:
            out.append(f"Cada cobro vas a pasar unos {money(usd)} a dólares (≈ {ars(out_pesos)} al cambio de hoy).")
        if usd > INCOME_USD - SPEND_USD:
            out.append(
                f"Es más de lo que te sobra por mes (unos {money(INCOME_USD - SPEND_USD)}): "
                "puede que tengas que usar ahorros para tus gastos."
            )
    elif k in (RuleKind.SAVE_FIXED, RuleKind.BUY_MONTHLY):
        out.append(f"{money(v)} por mes son ≈ {ars(v * ctx['today'])} al cambio de hoy.")
        if v > INCOME_USD - SPEND_USD:
            out.append(
                f"Es más de lo que te sobra por mes (unos {money(INCOME_USD - SPEND_USD)})."
            )
    return out
