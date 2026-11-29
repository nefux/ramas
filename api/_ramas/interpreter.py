from __future__ import annotations

import json
import logging
import math
import re
from typing import Any

import httpx

from .config import Settings, get_settings
from .money import ars, dots, money
from .schemas import (
    GoalInterpretResponse,
    GoalOptionSchema,
    InterpretResponse,
    PlanRule,
    RuleKind,
)
from .simulator import rate_context, rate_warnings

logger = logging.getLogger(__name__)

SYSTEM_PROMPT = """Sos el intérprete de planes financieros de Ramas (app argentina en español rioplatense).
Tu tarea es traducir el texto libre del usuario a UNA sola regla estructurada (JSON estricto) entre estos 7 tipos exactos:

1. "save_pct": Guardar un porcentaje (value: 5..80, múltiplo de 5) de cada cobro en dólares. goal=0.
2. "save_fixed": Guardar un monto fijo en USD (value: 10..500, múltiplo de 10) de cada cobro. goal=0.
3. "yield_idle": Poner a rendir lo que no use en X días (value: entero 1..30). goal=0.
4. "convert_on_rate": Pasar dólares a pesos si el dólar baja de X ARS/USD (value: 1000..1500, múltiplo de 10). goal=0.
5. "buy_on_rate": Comprar dólares si el dólar baja de X ARS/USD (value: 1000..1500, múltiplo de 10). goal=0.
6. "buy_monthly": Comprar un monto fijo en USD todos los meses (value: 10..500, múltiplo de 10). goal=0.
7. "save_goal": Guardar un porcentaje (value: 5..80, múltiplo de 5) de cada cobro hasta juntar una meta en USD (goal: 500..10000, múltiplo de 250).

Campos opcionales con defaults si el usuario no los menciona:
- "limit": máximo por movimiento en USD (100..1000, múltiplo de 50, default 500)
- "cushion": piso en pesos ARS que nunca se toca (0..1000000, múltiplo de 50000, default 200000)
- "goal": meta en USD (solo para save_goal, 0 en los demás)

Comprendé español argentino/LATAM coloquial:
- "quiero ahorrar un poco cuando cobro", "un 20% cada vez que me entra plata" -> save_pct
- "poner la plata parada a rendir", "hacer rendir lo que no uso" -> yield_idle (ej. 7 días)
- "comprar dólares a fin de mes / todos los meses" -> buy_monthly
- "juntar 3 lucas verdes" -> save_goal (3 lucas = 3000 USD)

Si el pedido es claro o tiene contexto suficiente, respondé:
{
  "understood": true,
  "rule": {"kind": "...", "value": 30, "limit": 500, "cushion": 200000, "goal": 0},
  "warnings": [],
  "suggestions": []
}

Si es ambiguo (ej. "quiero ahorrar" sin monto/porcentaje):
Podés devolver "understood": false con "ask" cálido y 3-4 "suggestions" concretas, O si proponés un borrador conservador, incluir "warnings" explicando qué asumiste y 3 "suggestions" alternativas.

Si es inentendible o sin intención financiera (ej. "sas", "hola"):
{
  "understood": false,
  "rule": null,
  "reason": "ambiguous",
  "ask": "Pregunta corta, amable y clara en español rioplatense",
  "suggestions": ["Guardar el 20 % de cada cobro en dólares", "Poner a rendir lo que no use en 7 días", "Comprar US$150 todos los meses"]
}
"""

GOAL_SYSTEM_PROMPT = """Sos el planificador de objetivos financieros de Ramas (app argentina en español rioplatense).
Extraé del texto del usuario un objetivo de ahorro claro en JSON estricto con este formato:
{
  "understood": true,
  "goal_label": "Viaje a Europa",
  "amount_usd": 3000,
  "months": 10,
  "summary": "Resumen corto en español rioplatense con US$ y punto de miles",
  "ask": null,
  "third_kind": "buy_on_rate"
}

Reglas:
- "goal_label": título corto y natural (ej. "Viaje a Europa", "Fondo de emergencia", "Comprar auto", "Protegerme del dólar").
- "amount_usd": entero en USD entre 250 y 50000 ("lucas verdes" = miles de USD). Si no dice monto, estimá uno realista para el objetivo.
- "months": entero entre 3 y 36 ("1 año" = 12). Si no dice plazo, estimá uno realista (ej. 6..12).
- "third_kind": elegí "buy_on_rate" o "save_pct" según lo que mejor complemente el objetivo.
- Si el texto es inentendible o no expresa ningún objetivo ni monto ni plazo (ej. "sas", "hola"), devolvé "understood": false y un "ask" corto en rioplatense pidiendo objetivo, monto en dólares y plazo.
"""

_GOAL_PRESETS: tuple[tuple[str, str, int, int], ...] = (
    (r"europa|madrid|espa[ñn]a|italia|par[ií]s|londres", "Viaje a Europa", 4000, 12),
    (r"bariloche|patagonia|ushuaia|mendoza|norte", "Viaje por Argentina", 1500, 6),
    (r"brasil|r[ií]o|florian[oó]polis|b[uú]zios", "Viaje a Brasil", 1800, 6),
    (r"viaj|vacacion|pasaje", "Viaje", 2500, 10),
    (r"emergencia|colch[oó]n|imprevisto|respaldo", "Fondo de emergencia", 2500, 10),
    (r"auto|coche|veh[ií]culo|camioneta", "Comprar auto", 8000, 24),
    (r"moto|scooter", "Comprar moto", 3000, 12),
    (r"mudanz|depto|departamento|alquiler|casa|terreno", "Mudanza y hogar", 2500, 10),
    (r"compu|notebook|macbook|pc|celular|iphone|tecnolog", "Equipamiento y tecnología", 1500, 6),
    (r"inflaci[oó]n|proteg|resguard|cubrir|devalu", "Protegerme del dólar", 2000, 8),
    (r"estudi|m[aá]ster|posgrado|curso|facultad", "Estudios y formación", 2000, 10),
    (r"casamiento|boda|fiesta|cumple", "Evento especial", 3000, 12),
)


def _clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, v))


def _snap_step(v: float, step: int, lo: float, hi: float) -> float:
    clamped = _clamp(float(v), lo, hi)
    snapped = math.floor(clamped / step + 0.5) * step
    return float(int(_clamp(snapped, lo, hi)))


def _strip_json_fences(text: str) -> str:
    cleaned = text.strip()
    if cleaned.startswith("```"):
        lines = cleaned.splitlines()
        if lines and lines[0].startswith("```"):
            lines = lines[1:]
        if lines and lines[-1].strip() == "```":
            lines = lines[:-1]
        cleaned = "\n".join(lines).strip()
    return cleaned


def normalize_rule(rule: PlanRule) -> PlanRule:
    """Asegura que los valores queden dentro de los rangos y múltiplos del RuleEditor (§2.A)."""
    limit = _snap_step(rule.limit, 50, 100, 1000)
    cushion = _snap_step(rule.cushion, 50_000, 0, 1_000_000)
    goal = 0.0

    if rule.kind == RuleKind.SAVE_PCT:
        value = _snap_step(rule.value, 5, 5, 80)
    elif rule.kind == RuleKind.SAVE_FIXED:
        value = _snap_step(rule.value, 10, 10, 500)
    elif rule.kind == RuleKind.YIELD_IDLE:
        value = _snap_step(rule.value, 1, 1, 30)
    elif rule.kind in (RuleKind.CONVERT_ON_RATE, RuleKind.BUY_ON_RATE):
        value = _snap_step(rule.value, 10, 1000, 1500)
    elif rule.kind == RuleKind.BUY_MONTHLY:
        value = _snap_step(rule.value, 10, 10, 500)
    else:  # SAVE_GOAL
        value = _snap_step(rule.value, 5, 5, 80)
        raw_goal = rule.goal if rule.goal > 0 else 2000
        goal = _snap_step(raw_goal, 250, 500, 10000)

    return PlanRule(
        kind=rule.kind,
        value=value,
        limit=limit,
        cushion=cushion,
        goal=goal,
    )


def _num_ar(raw: str) -> float | None:
    """'100.000' → 100000 · '1,5' → 1.5 · '2.5' (decimal) → 2.5."""
    raw = raw.strip()
    if re.fullmatch(r"\d{1,3}(?:\.\d{3})+", raw):
        raw = raw.replace(".", "")
    raw = raw.replace(",", ".")
    try:
        return float(raw)
    except ValueError:
        return None


_N = r"(\d+(?:[.,]\d+)*)"


def parse_money(text_low: str) -> tuple[float, str] | None:
    """Monto y moneda ("USD" o "ARS") con expresiones argentinas.

    - Dólares: "US$300", "3 lucas verdes" (miles de US$), "500 dólares", "1,5k usd".
    - Pesos: "$2.000.000" ("$" solo = pesos en Argentina), "50 lucas" (miles de $),
      "2 palos" / "3 millones" (millones de $), "100 mil pesos".
    - Sin moneda: se toma en dólares (la app trabaja en US$).
    """
    t = text_low.replace("u$s", "us$").replace("u$d", "us$")
    checks: tuple[tuple[str, float, str], ...] = (
        (_N + r"\s*(?:lucas|mil)\s+verdes", 1000, "USD"),
        (_N + r"\s*(?:mil|k)\s*(?:de\s+)?(?:d[oó]lares|usd|usdt|usdc|us\$)", 1000, "USD"),
        (_N + r"\s*(?:millones?|palos?)\s+(?:de\s+)?(?:d[oó]lares|usd|verdes)", 1_000_000, "USD"),
        (_N + r"\s*(?:millones?|palos?)(?:\s+de\s+pesos)?", 1_000_000, "ARS"),
        (_N + r"\s*(?:lucas|mil\s+pesos)", 1000, "ARS"),
        (r"(?:us\$|usd)\s*" + _N, 1, "USD"),
        (r"(?<![a-z])\$\s*" + _N, 1, "ARS"),
        (_N + r"\s*(?:d[oó]lares|usd|usdt|usdc|verdes)", 1, "USD"),
        (_N + r"\s*(?:pesos|ars)\b", 1, "ARS"),
        (_N + r"\s*(?:mil|k)\b", 1000, "USD"),
    )
    for pattern, mult, ccy in checks:
        m = re.search(pattern, t)
        if m:
            val = _num_ar(m.group(1))
            if val is not None:
                return val * mult, ccy
    return None


def _extract_usd_amount(text_low: str) -> float | None:
    """Monto en US$: si vino en pesos, se convierte con la cotización de hoy."""
    parsed = parse_money(text_low)
    if parsed is None:
        return None
    amount, ccy = parsed
    return amount if ccy == "USD" else amount / rate_context()["today"]


_FRACTIONS = (
    (r"\b(?:la\s+)?mitad\b", 50.0),
    (r"\bun\s+cuarto\b", 25.0),
    (r"\bun\s+tercio\b", 35.0),  # ~33 %, redondeado al paso de 5 %
)


def _fraction_pct(text: str) -> float | None:
    for pattern, value in _FRACTIONS:
        if re.search(pattern, text):
            return value
    return None


def parse_plan_fallback(text: str, context: str | None = None) -> PlanRule | None:
    """Intérprete determinista de respaldo (compatible con context multi-paso)."""
    t_cur = text.strip().lower()
    t_ctx = context.strip().lower() if context else ""
    t = f"{t_ctx} {t_cur}".strip() if t_ctx else t_cur

    def find_first(pattern: str, source: str) -> float | None:
        m = re.search(pattern, source)
        if not m:
            return None
        try:
            return float(m.group(1).replace(".", ""))
        except ValueError:
            return None

    def find_prefer_current(pattern: str) -> float | None:
        val = find_first(pattern, t_cur)
        if val is not None:
            return val
        return find_first(pattern, t_ctx) if t_ctx else None

    pct = find_prefer_current(r"(\d{1,3})\s*(?:%|por\s*ciento|porciento)")
    if pct is None:
        # Fracciones habladas: "la mitad", "un cuarto", "un tercio".
        pct = _fraction_pct(t_cur) or (_fraction_pct(t_ctx) if t_ctx else None)
    days = find_prefer_current(r"(\d{1,3})\s*d[ií]as?")
    usd = _extract_usd_amount(t_cur)
    if usd is None and t_ctx:
        usd = _extract_usd_amount(t_ctx)

    big_number = find_prefer_current(r"(?<![\$\d.])(\d{1,3}(?:\.\d{3})+|\d{4,})")
    dollar = bool(re.search(r"d[oó]lar|usd|verde", t))
    drops = bool(re.search(r"baja|debajo|menos de|cae", t))
    buys = bool(re.search(r"compr", t))
    monthly = bool(re.search(r"cada mes|todos los meses|por mes|mensual|a fin de mes", t))
    goal = bool(re.search(r"meta|juntar|hasta tener|hasta llegar", t))
    idle_yield = bool(re.search(r"rend|plata parada|sin usar|no us[eo]", t))

    if idle_yield:
        return normalize_rule(PlanRule(kind=RuleKind.YIELD_IDLE, value=days or 7))
    if dollar and drops and big_number is not None:
        return normalize_rule(
            PlanRule(
                kind=RuleKind.BUY_ON_RATE if buys else RuleKind.CONVERT_ON_RATE,
                value=big_number,
            )
        )
    if goal and usd is not None:
        return normalize_rule(
            PlanRule(
                kind=RuleKind.SAVE_GOAL,
                value=pct or 20,
                goal=usd,
            )
        )
    if buys and monthly and usd is not None:
        return normalize_rule(PlanRule(kind=RuleKind.BUY_MONTHLY, value=usd))
    if pct is not None and pct > 0:
        return normalize_rule(PlanRule(kind=RuleKind.SAVE_PCT, value=pct))
    if usd is not None and usd > 0:
        return normalize_rule(PlanRule(kind=RuleKind.SAVE_FIXED, value=usd))
    return None


def _build_plan_ask_and_suggestions(text: str, context: str | None = None) -> tuple[str, list[str]]:
    combined = f"{context or ''} {text}".lower()
    if any(w in combined for w in ("rend", "parada", "invert", "interés", "interes")):
        return (
            "¿Después de cuántos días sin usar tus dólares querés que te proponga ponerlos a rendir?",
            [
                "Poner a rendir lo que no use en 7 días",
                "Poner a rendir lo que no use en 14 días",
                "Guardar el 20 % de cada cobro en dólares",
            ],
        )
    if any(w in combined for w in ("dolar", "dólar", "cotiz", "baja", "barato")):
        return (
            "¿Querés comprar dólares todos los meses por un monto fijo o cuando baje de cierta cotización?",
            [
                "Comprar dólares si baja de 1.250",
                "Pasar a pesos si el dólar baja de 1.250",
                "Comprar US$150 todos los meses",
            ],
        )
    if any(w in combined for w in ("ahorr", "guard", "junt", "meta", "cobro", "sueldo")):
        return (
            "¿Qué porcentaje o monto fijo en dólares querés guardar cada vez que cobrás?",
            [
                "Guardar el 20 % de cada cobro en dólares",
                "Guardar US$200 de cada cobro",
                "Guardar el 25 % hasta juntar US$3.000",
                "Poner a rendir lo que no use en 7 días",
            ],
        )
    return (
        "No llegué a entender qué querés automatizar. ¿Querés guardar un porcentaje de cada cobro, comprar dólares o poner a rendir tu saldo?",
        [
            "Guardar el 20 % de cada cobro en dólares",
            "Guardar US$150 de cada cobro",
            "Poner a rendir lo que no use en 7 días",
            "Comprar dólares si baja de 1.250",
        ],
    )


def _clean_suggestions(raw: Any, fallback: list[str]) -> list[str]:
    if isinstance(raw, list):
        items = [str(x).strip() for x in raw if str(x).strip()]
        if items:
            return items[:4]
    return fallback


def _build_understood_response(
    rule: PlanRule,
    *,
    extra_warnings: list[str] | None = None,
    suggestions: list[str] | None = None,
) -> InterpretResponse:
    norm = normalize_rule(rule)
    warnings: list[str] = []
    if norm.warning:
        warnings.append(norm.warning)
    # Primero lo que asumió la IA; después los avisos según la cotización real
    # (umbrales que nunca se cumplen, equivalencias en pesos…).
    for w in extra_warnings or []:
        cleaned = str(w).strip()
        if cleaned and cleaned not in warnings:
            warnings.append(cleaned)
    for w in rate_warnings(norm):
        if w not in warnings:
            warnings.append(w)
    return InterpretResponse(
        understood=True,
        rule=norm,
        warnings=warnings,
        suggestions=suggestions or [],
    )


async def _post_deepseek_json(
    *,
    messages: list[dict[str, str]],
    settings: Settings,
    http_client: httpx.AsyncClient | None = None,
) -> dict[str, Any] | None:
    if not settings.has_deepseek:
        return None

    url = f"{settings.deepseek_base_url.rstrip('/')}/chat/completions"
    headers = {
        "Authorization": f"Bearer {settings.deepseek_api_key}",
        "Content-Type": "application/json",
    }
    body: dict[str, Any] = {
        "model": settings.deepseek_model,
        "temperature": 0.0,
        "response_format": {"type": "json_object"},
        "messages": messages,
    }

    try:
        if http_client is not None:
            resp = await http_client.post(url, headers=headers, json=body)
            resp.raise_for_status()
            data = resp.json()
        else:
            async with httpx.AsyncClient(timeout=settings.deepseek_timeout_seconds) as client:
                resp = await client.post(url, headers=headers, json=body)
                resp.raise_for_status()
                data = resp.json()
        content = data["choices"][0]["message"]["content"]
        parsed = json.loads(_strip_json_fences(str(content)))
        return parsed if isinstance(parsed, dict) else None
    except Exception as exc:  # pragma: no cover - fallback covers failures
        logger.warning("DeepSeek interpret failed, using fallback parser: %s", exc)
        return None


async def interpret_with_deepseek(
    text: str,
    settings: Settings,
    *,
    http_client: httpx.AsyncClient | None = None,
    context: str | None = None,
) -> InterpretResponse | None:
    user_content = (
        f"Contexto previo: {context.strip()}\nAclaración actual: {text.strip()}"
        if context and context.strip()
        else text.strip()
    )
    ctx = rate_context()
    rates_note = (
        f"Datos del mercado: hoy 1 dólar = ${ctx['today']:.0f} ARS; en los últimos 6 meses el dólar MEP "
        f"estuvo entre ${ctx['low']:.0f} y ${ctx['high']:.0f} (promedio ${ctx['avg']:.0f}). "
        "El usuario cobra unos US$1.200 por mes (llegan en pesos) y gasta unos US$840. "
        "Usá estos datos: si un umbral de cotización nunca se habría cumplido o se cumple siempre, "
        "decilo en 'warnings'; si el usuario da montos en pesos, convertilos a USD con la cotización de hoy."
    )
    parsed = await _post_deepseek_json(
        messages=[
            {"role": "system", "content": SYSTEM_PROMPT + "\n" + rates_note},
            {"role": "user", "content": user_content},
        ],
        settings=settings,
        http_client=http_client,
    )
    if parsed is None:
        return None

    _, default_suggestions = _build_plan_ask_and_suggestions(text, context)

    if parsed.get("understood") and isinstance(parsed.get("rule"), dict):
        try:
            rule = PlanRule.model_validate(parsed["rule"])
            raw_warnings = parsed.get("warnings")
            extra_warnings = (
                [str(w) for w in raw_warnings] if isinstance(raw_warnings, list) else []
            )
            raw_sugs = parsed.get("suggestions")
            suggestions = (
                [str(s).strip() for s in raw_sugs if str(s).strip()][:4]
                if isinstance(raw_sugs, list)
                else []
            )
            return _build_understood_response(
                rule,
                extra_warnings=extra_warnings,
                suggestions=suggestions,
            )
        except Exception as exc:
            logger.warning("Invalid rule returned by DeepSeek: %s", exc)
            return None

    default_ask, _ = _build_plan_ask_and_suggestions(text, context)
    return InterpretResponse(
        understood=False,
        rule=None,
        warnings=[],
        reason=str(parsed.get("reason") or "ambiguous"),
        ask=str(parsed.get("ask") or default_ask),
        suggestions=_clean_suggestions(parsed.get("suggestions"), default_suggestions),
    )


async def interpret_plan(
    text: str,
    settings: Settings | None = None,
    *,
    http_client: httpx.AsyncClient | None = None,
    context: str | None = None,
) -> InterpretResponse:
    cfg = settings or get_settings()
    llm_result = await interpret_with_deepseek(
        text,
        cfg,
        http_client=http_client,
        context=context,
    )
    if llm_result is not None:
        return llm_result

    fallback_rule = parse_plan_fallback(text, context=context)
    if fallback_rule is not None:
        return _build_understood_response(fallback_rule)

    ask, suggestions = _build_plan_ask_and_suggestions(text, context)
    return InterpretResponse(
        understood=False,
        rule=None,
        warnings=[],
        reason="ambiguous",
        ask=ask,
        suggestions=suggestions,
    )


def _extract_profile_numbers(profile: Any) -> tuple[float, float, float]:
    if profile is None:
        return 1200.0, 840.0, 1280.0
    if isinstance(profile, dict):
        income = float(profile.get("income", 0) or 0)
        spend = float(profile.get("spend", 0) or 0)
        rate = float(profile.get("rate", 1280) or 1280)
        return income, spend, rate
    income = float(getattr(profile, "income", 0) or 0)
    spend = float(getattr(profile, "spend", 0) or 0)
    rate = float(getattr(profile, "rate", 1280) or 1280)
    return income, spend, rate


def _build_goal_options(
    *,
    amount_usd: int,
    months: int,
    income: float,
    rate: float,
    third_kind: str = "buy_on_rate",
) -> list[GoalOptionSchema]:
    per_month = max(10, math.ceil(amount_usd / months))
    limit = _snap_step(max(500.0, min(1000.0, float(per_month))), 50, 100, 1000)
    pct_raw = (per_month / income * 100.0) if income > 0 else 25.0

    save_goal_rule = normalize_rule(
        PlanRule(
            kind=RuleKind.SAVE_GOAL,
            value=pct_raw,
            limit=limit,
            cushion=200_000,
            goal=amount_usd,
        )
    )
    buy_monthly_rule = normalize_rule(
        PlanRule(
            kind=RuleKind.BUY_MONTHLY,
            value=per_month,
            limit=limit,
            cushion=200_000,
            goal=0,
        )
    )

    if third_kind == "save_pct":
        third_rule = normalize_rule(
            PlanRule(
                kind=RuleKind.SAVE_PCT,
                value=pct_raw,
                limit=limit,
                cushion=200_000,
                goal=0,
            )
        )
        third_opt = GoalOptionSchema(
            name="Ahorro continuo por cobro",
            detail=f"Apartás el {int(third_rule.value)} % de cada cobro en dólares sin tope fijo.",
            rule=third_rule,
        )
    else:
        target_rate = _snap_step(rate * 0.97, 10, 1000, 1500)
        third_rule = normalize_rule(
            PlanRule(
                kind=RuleKind.BUY_ON_RATE,
                value=target_rate,
                limit=limit,
                cushion=200_000,
                goal=0,
            )
        )
        third_opt = GoalOptionSchema(
            name="Oportunidad por cotización",
            detail=f"Comprás dólares automáticamente cuando baje de {dots(third_rule.value)}.",
            rule=third_rule,
        )

    return [
        GoalOptionSchema(
            name="Meta automática por cobro",
            detail=f"Guardás el {int(save_goal_rule.value)} % de cada ingreso hasta llegar a {money(save_goal_rule.goal)}.",
            rule=save_goal_rule,
        ),
        GoalOptionSchema(
            name="Compra mensual fija",
            detail=f"Comprás {money(buy_monthly_rule.value)} todos los meses para avanzar parejo.",
            rule=buy_monthly_rule,
        ),
        third_opt,
    ]


def _finalize_goal_response(
    *,
    understood: bool,
    goal_label: str,
    raw_amount: float,
    raw_months: float,
    profile: Any,
    summary: str | None = None,
    ask: str | None = None,
    third_kind: str = "buy_on_rate",
    used_ai: bool = False,
) -> GoalInterpretResponse:
    income, spend, rate = _extract_profile_numbers(profile)
    amount_usd = int(_clamp(round(raw_amount), 250, 50_000))
    months = int(_clamp(round(raw_months), 3, 36))
    per_month = math.ceil(amount_usd / months)

    adjustments: list[str] = []
    if raw_months and round(raw_months) != months:
        adjustments.append(
            f"Ajusté el plazo a {months} meses (se puede entre 3 y 36)."
        )
    if raw_amount and round(raw_amount) != amount_usd:
        adjustments.append(
            f"Ajusté el monto a {money(amount_usd)} (se puede entre US$250 y US$50.000)."
        )

    warning: str | None = None
    if income > 0:
        spare = max(0.0, income - spend)
        if per_month > spare:
            suggested_months = min(36, max(months + 1, math.ceil(amount_usd / max(100.0, spare)))) if spare >= 100 else 36
            warning = (
                f"Necesitarías {money(per_month)} por mes y hoy te quedan libres unos {money(round(spare))} por mes. "
                f"Podés estirar el plazo a {suggested_months} meses o bajar el objetivo."
            )

    if adjustments:
        warning = " ".join([*adjustments, *([warning] if warning else [])])

    clean_label = goal_label.strip()[:60] or "Meta de ahorro"
    resolved_summary = (
        summary.strip()
        if summary and summary.strip()
        else f"Para {clean_label.lower()} ({money(amount_usd)} en {months} meses) necesitás apartar unos {money(per_month)} por mes."
    )

    options = _build_goal_options(
        amount_usd=amount_usd,
        months=months,
        income=income,
        rate=rate,
        third_kind=third_kind,
    )

    return GoalInterpretResponse(
        understood=understood,
        goal_label=clean_label,
        amount_usd=amount_usd,
        months=months,
        summary=resolved_summary,
        warning=warning,
        ask=ask,
        options=options,
        used_ai=used_ai,
    )


def parse_goal_fallback(
    text: str,
    *,
    profile: Any = None,
) -> GoalInterpretResponse:
    """Intérprete determinista de objetivos con validación de rango y factibilidad."""
    t = text.strip().lower()
    _, _, rate = _extract_profile_numbers(profile)

    amount = _extract_usd_amount(t)
    if amount is None:
        ars_match = re.search(r"(\d+(?:[.,]\d+)?)\s*(?:millones?\s+de\s+)?(?:pesos|ars)", t)
        if ars_match:
            try:
                raw_ars = float(ars_match.group(1).replace(".", "").replace(",", "."))
                if "millon" in t:
                    raw_ars *= 1_000_000
                amount = raw_ars / max(1.0, rate)
            except ValueError:
                amount = None

    months: float | None = None
    m_months = re.search(r"(\d{1,2})\s*mes(?:es)?", t)
    if m_months:
        months = float(m_months.group(1))
    else:
        m_years = re.search(r"(\d{1,2})\s*a[ñn]os?", t)
        words = {"un": 1, "uno": 1, "dos": 2, "tres": 3}
        m_word = re.search(r"\b(un|uno|dos|tres)\s+a[ñn]os?\b", t)
        if "año y medio" in t or "ano y medio" in t:
            months = 18.0
        elif m_years:
            months = float(m_years.group(1)) * 12.0
        elif m_word:
            months = words[m_word.group(1)] * 12.0
        elif "medio año" in t or "6 meses" in t:
            months = 6.0

    matched_label: str | None = None
    preset_amount = 2000.0
    preset_months = 10.0
    for pattern, label, p_amt, p_months in _GOAL_PRESETS:
        if re.search(pattern, t):
            matched_label = label
            preset_amount = float(p_amt)
            preset_months = float(p_months)
            break

    has_goal_intent = bool(
        matched_label is not None
        or amount is not None
        or months is not None
        or re.search(r"ahorr|junt|meta|objetivo|compr|pagar", t)
    )

    if not has_goal_intent:
        return _finalize_goal_response(
            understood=False,
            goal_label="Meta de ahorro",
            raw_amount=2000,
            raw_months=10,
            profile=profile,
            ask="Contame qué objetivo querés alcanzar, cuánto necesitás en dólares y en cuántos meses (por ejemplo: 'Viaje a Europa de US$3.500 en 10 meses').",
            used_ai=False,
        )

    goal_label = matched_label or "Meta de ahorro"
    final_amount = amount if amount is not None else preset_amount
    final_months = months if months is not None else preset_months
    third_kind = "buy_on_rate" if re.search(r"d[oó]lar|barato|proteg|baj|cotiz", t) else "save_pct"

    res = _finalize_goal_response(
        understood=True,
        goal_label=goal_label,
        raw_amount=final_amount,
        raw_months=final_months,
        profile=profile,
        third_kind=third_kind,
        used_ai=False,
    )
    # Si lo dijo en pesos, contar cómo se interpretó (al cambio de hoy).
    money_in = parse_money(t)
    if money_in is not None and money_in[1] == "ARS":
        res.summary = (
            f"Tomé {ars(round(money_in[0]))} como pesos: son unos {money(round(money_in[0] / rate_context()['today']))} "
            f"al cambio de hoy ({ars(rate_context()['today'])}). {res.summary}"
        )
    return res


async def interpret_goal(
    text: str,
    *,
    profile: Any = None,
    settings: Settings | None = None,
    http_client: httpx.AsyncClient | None = None,
) -> GoalInterpretResponse:
    """Interpreta un objetivo en lenguaje natural usando DeepSeek con respaldo determinista."""
    cfg = settings or get_settings()
    income, spend, rate = _extract_profile_numbers(profile)
    profile_hint = json.dumps(
        {"income_usd": income, "spend_usd": spend, "rate_ars": rate},
        ensure_ascii=False,
    )

    parsed = await _post_deepseek_json(
        messages=[
            {"role": "system", "content": GOAL_SYSTEM_PROMPT},
            {
                "role": "user",
                "content": f"Perfil financiero: {profile_hint}\nObjetivo del usuario: {text.strip()}",
            },
        ],
        settings=cfg,
        http_client=http_client,
    )
    if parsed is None:
        return parse_goal_fallback(text, profile=profile)

    understood = bool(parsed.get("understood", True))
    try:
        raw_amount = float(parsed.get("amount_usd") or 2000)
        raw_months = float(parsed.get("months") or 10)
    except (TypeError, ValueError):
        return parse_goal_fallback(text, profile=profile)

    goal_label = str(parsed.get("goal_label") or "Meta de ahorro")
    summary = str(parsed.get("summary") or "").strip() or None
    ask = str(parsed.get("ask") or "").strip() or None
    if not understood and not ask:
        ask = "Contame qué querés lograr, cuánto necesitás en dólares y en cuántos meses."

    third_raw = str(parsed.get("third_kind") or "buy_on_rate").strip()
    third_kind = third_raw if third_raw in {"buy_on_rate", "save_pct"} else "buy_on_rate"

    return _finalize_goal_response(
        understood=understood,
        goal_label=goal_label,
        raw_amount=raw_amount,
        raw_months=raw_months,
        profile=profile,
        summary=summary,
        ask=ask,
        third_kind=third_kind,
        used_ai=True,
    )
