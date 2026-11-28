from __future__ import annotations

import json
import logging
import math
import re
from typing import Any

import httpx

from .config import Settings
from .schemas import InterpretResponse, PlanRule, RuleKind

logger = logging.getLogger(__name__)

SYSTEM_PROMPT = """Eres el intérprete de planes financieros de Ramas (app argentina en español).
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

Responde SIEMPRE un objeto JSON válido con este formato:
Si se entiende sin ambigüedad:
{
  "understood": true,
  "rule": {"kind": "...", "value": 30, "limit": 500, "cushion": 200000, "goal": 0}
}

Si es ambiguo o no corresponde a ninguno de los 7 tipos:
{
  "understood": false,
  "rule": null,
  "reason": "ambiguous",
  "ask": "Pregunta corta y clara en español rioplatense para aclarar"
}
"""


def _clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, v))


def _snap_step(v: float, step: int, lo: float, hi: float) -> float:
    clamped = _clamp(float(v), lo, hi)
    snapped = math.floor(clamped / step + 0.5) * step
    return float(int(_clamp(snapped, lo, hi)))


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


def parse_plan_fallback(text: str) -> PlanRule | None:
    """Intérprete determinista de respaldo (equivalente a app/lib/data/plan_parser.dart)."""
    t = text.lower()

    def find(pattern: str) -> float | None:
        m = re.search(pattern, t)
        if not m:
            return None
        try:
            return float(m.group(1).replace(".", ""))
        except ValueError:
            return None

    pct = find(r"(\d{1,3})\s*%")
    days = find(r"(\d{1,3})\s*d[ií]as?")
    usd = find(r"(?:us)?\$\s*(\d[\d.]*)")
    big_number = find(r"(?<![\$\d.])(\d{1,3}(?:\.\d{3})+|\d{4,})")
    dollar = bool(re.search(r"d[oó]lar", t))
    drops = bool(re.search(r"baja|debajo|menos de|cae", t))
    buys = bool(re.search(r"compr", t))
    monthly = bool(re.search(r"cada mes|todos los meses|por mes|mensual", t))
    goal = bool(re.search(r"meta|juntar|hasta tener|hasta llegar", t))

    if "rend" in t:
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


def _build_understood_response(rule: PlanRule) -> InterpretResponse:
    norm = normalize_rule(rule)
    warnings = [norm.warning] if norm.warning else []
    return InterpretResponse(understood=True, rule=norm, warnings=warnings)


async def interpret_with_deepseek(text: str, settings: Settings) -> InterpretResponse | None:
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
        "messages": [
            {"role": "system", "content": SYSTEM_PROMPT},
            {"role": "user", "content": text.strip()},
        ],
    }

    try:
        async with httpx.AsyncClient(timeout=settings.deepseek_timeout_seconds) as client:
            resp = await client.post(url, headers=headers, json=body)
            resp.raise_for_status()
            data = resp.json()
        content = data["choices"][0]["message"]["content"]
        parsed = json.loads(content)
    except Exception as exc:  # pragma: no cover - fallback covers failures
        logger.warning("DeepSeek interpret failed, using fallback parser: %s", exc)
        return None

    if parsed.get("understood") and isinstance(parsed.get("rule"), dict):
        try:
            rule = PlanRule.model_validate(parsed["rule"])
            return _build_understood_response(rule)
        except Exception as exc:
            logger.warning("Invalid rule returned by DeepSeek: %s", exc)
            return None

    return InterpretResponse(
        understood=False,
        rule=None,
        warnings=[],
        reason=str(parsed.get("reason") or "ambiguous"),
        ask=str(
            parsed.get("ask")
            or "¿Podés contarme un poco más? Por ejemplo: qué porcentaje o monto querés guardar."
        ),
    )


async def interpret_plan(text: str, settings: Settings) -> InterpretResponse:
    llm_result = await interpret_with_deepseek(text, settings)
    if llm_result is not None:
        return llm_result

    fallback_rule = parse_plan_fallback(text)
    if fallback_rule is not None:
        return _build_understood_response(fallback_rule)

    return InterpretResponse(
        understood=False,
        rule=None,
        warnings=[],
        reason="ambiguous",
        ask="¿Qué porcentaje o monto querés guardar de cada cobro?",
    )
