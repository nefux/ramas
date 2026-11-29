"""
Agente IA de Ramas con tool-calling sobre belo_mcp y conocimiento completo de la app.

Usa DeepSeek (`/chat/completions` con `tools`) dándole acceso EXCLUSIVO a las
herramientas de lectura y cotización segura de belo_mcp:
- belo_get_balances
- belo_list_transactions
- belo_list_vaults
- belo_preview_swap

NUNCA expone confirm_swap, transfers ni PIX al LLM.
Si el modelo decide `"propose"`, Python recalcula y valida los montos con
`engine.py` (`limit`, `cushion`, `goal`) antes de guardar la Proposal en DB.
"""

from __future__ import annotations

import json
import logging
import re
import time
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from typing import Any, Optional

import httpx

from belo_mcp import BeloMCPClient, BeloRamasBridge, BeloToolError

from .config import Settings
from .engine import (
    build_buy_on_rate_proposal,
    build_convert_on_rate_proposal,
    build_save_proposal,
    build_yield_idle_proposal,
    utc_now,
)
from .money import ars, dots, money
from .simulator import simulate_plan
from .interpreter import parse_plan_fallback
from .schemas import PlanRule, Proposal, RuleKind

logger = logging.getLogger(__name__)

_ARS_CODES = {"ARGt", "ARS"}
_USD_STABLECOINS = {"USDT", "USDC", "USD", "DAI"}
_INCOME_RULE_KINDS = {
    RuleKind.SAVE_PCT,
    RuleKind.SAVE_FIXED,
    RuleKind.SAVE_GOAL,
    RuleKind.BUY_MONTHLY,
}

# Solo herramientas de lectura o cotización segura (sin efectos irreversibles)
_ALLOWED_TOOLS: tuple[dict[str, Any], ...] = (
    {
        "type": "function",
        "function": {
            "name": "belo_get_balances",
            "description": "Obtiene los saldos disponibles en belo por moneda (ARGt=pesos argentinos, USDT, USDC, DAI, BTC, ETH) y tasas de rendimiento.",
            "parameters": {"type": "object", "properties": {}, "additionalProperties": False},
        },
    },
    {
        "type": "function",
        "function": {
            "name": "belo_list_transactions",
            "description": "Lista movimientos recientes de la cuenta belo (depósitos, swaps, transferencias, tarjeta, PIX, rendimientos).",
            "parameters": {
                "type": "object",
                "properties": {
                    "limit": {"type": "integer", "minimum": 1, "maximum": 50},
                    "type": {
                        "type": "string",
                        "enum": ["deposit", "withdrawal", "swap", "transfer", "pix_payout"],
                    },
                    "currency": {"type": "string"},
                },
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "belo_list_vaults",
            "description": "Lista las bóvedas de ahorro (vaults) y sus tasas anuales.",
            "parameters": {
                "type": "object",
                "properties": {"currencyCode": {"type": "string"}},
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "belo_preview_swap",
            "description": "Cotiza una conversión entre monedas (ej: USDT/ARGt) sin mover plata real.",
            "parameters": {
                "type": "object",
                "properties": {
                    "pairCode": {"type": "string", "description": "Ej: USDT/ARGt"},
                    "quoteAmount": {"type": "string", "description": "Monto decimal como string, ej: 100.00"},
                    "quoteCurrency": {"type": "string", "description": "Ej: USDT o ARGt"},
                    "type": {"type": "string", "enum": ["BUY", "SELL"]},
                },
                "required": ["pairCode", "quoteAmount", "quoteCurrency", "type"],
            },
        },
    },
)

_ALLOWED_TOOL_NAMES = {t["function"]["name"] for t in _ALLOWED_TOOLS}

_ANALYZE_SYSTEM_PROMPT = """Sos el Agente financiero de Ramas evaluando la cuenta del usuario.
Tu rol es:
1. Consultar las herramientas de belo que necesites (balances, transacciones recientes, vaults o preview_swap).
2. Evaluar el plan activo del usuario (`rule`) y las propuestas pendientes.
3. Responder ÚNICAMENTE con un objeto JSON válido con esta estructura exacta:
{
  "decision": "propose" | "wait",
  "operation": "save_income" | "buy_on_rate" | "convert_on_rate" | "yield_idle" | null,
  "amount_usd": <number o null>,
  "reason": "<explicación en español rioplatense basada en los datos, máx 220 chars, sin empezar con '¿Por qué?', usando solo **negritas**>",
  "message": "<resumen corto para mostrar al usuario>"
}

Reglas estrictas:
- NUNCA inventes saldos ni cotizaciones: consultá los tools primero.
- Si el plan está pausado, no existe plan activo, o ya hay una propuesta pendiente, devolvé `"decision": "wait"`.
- Si no hay saldo suficiente o no se cumple el disparador del plan (ej: sin nuevo depósito o cotización arriba del límite), devolvé `"decision": "wait"`.
- Nunca asumas que moviste dinero: vos solo proponés para que la persona apruebe.
- Formato de montos obligatorio: dólares con `US$` y punto de miles (ej: `US$1.200`, `US$2,40`), pesos argentinos con `$` sin decimales (ej: `$200.000`).
- En `reason` prohibido usar listas (`-`, `*`), encabezados (`#`), backticks (`` ` ``) ni links Markdown: solo texto plano y `**negritas**` cerradas."""

_ASK_SYSTEM_PROMPT = """Sos el asistente financiero de Ramas, un copiloto experto en finanzas personales y en el funcionamiento completo de la app Ramas.
Respondé siempre en español rioplatense (vos), claro, cercano y conciso.

Todo lo que tenés que saber sobre Ramas:
- Qué es Ramas: un copiloto financiero que convierte reglas simples ("ramas") en propuestas concretas sobre tu cuenta belo. **Nunca se mueve plata sin tu OK explícito.**
- Las 7 reglas ("ramas") disponibles:
  1. `save_pct`: guardar un porcentaje (5 %..80 %) de cada cobro en dólares.
  2. `save_fixed`: guardar un monto fijo en dólares (US$10..US$500) por cada cobro.
  3. `yield_idle`: poner a rendir en bóveda lo que no uses en X días (1..30 días).
  4. `convert_on_rate`: pasar dólares a pesos si el dólar baja de cierto valor ($1.000..$1.500).
  5. `buy_on_rate`: comprar dólares si el dólar baja de cierto valor ($1.000..$1.500).
  6. `buy_monthly`: comprar un monto fijo en dólares (US$10..US$500) todos los meses.
  7. `save_goal`: guardar un porcentaje de cada cobro hasta juntar una meta en dólares (US$500..US$10.000).
  Cada regla además tiene un límite máximo por operación (`limit`) y un colchón en pesos que nunca se toca (`cushion`).
- Simulador: antes de activar una regla, comparás 6 meses históricos entre **"Lo que hiciste"** (sin plan) vs **"Con este plan"**, viendo 3 escenarios posibles.
- Flujo de aprobación (`/aprobar`): cuando se dispara una regla, se crea una propuesta pendiente con vencimiento, detalle exacto y cotización. Si el dólar cambia más de 1 %, la propuesta se cancela y se arma una nueva. Las bóvedas de rendimiento son solo lectura desde belo MCP (se mueven desde la app de belo).
- Conexión con Belo (`/belo`): vinculás tu cuenta real por OAuth PKCE para consultar saldos, bóvedas, movimientos y ejecutar swaps únicamente cuando aprobás una propuesta.

Reglas estrictas para tus respuestas:
- Tené en cuenta la fuente de datos indicada en el contexto: `"simulada (cuenta demo / Belo simulado)"`, `"en vivo (Belo conectado)"` o `"cuenta Ramas sin Belo conectado"`. Aclará con naturalidad cuando estés mostrando datos simulados de demo o cuando falte conectar Belo.
- Si tenés herramientas de belo disponibles, consultalas para dar números reales/simulados exactos; NUNCA inventes saldos, tasas ni cotizaciones.
- Formateá siempre dólares con `US$` y punto de miles (ej: `US$1.200`, `US$2,40`) y pesos argentinos con `$` sin decimales (ej: `$200.000`).
- Para enfatizar usá únicamente `**negritas**` con doble asterisco; nunca uses `*cursivas*` con asterisco simple ni backticks.
- Nunca digas que ejecutaste o moviste dinero desde el chat (solo consultás, cotizás o sugerís aprobar/simular).
- Nunca muestres nombres técnicos de tools (como `belo_get_balances`) ni códigos de error internos."""


def _clean_chat_markdown(text: str) -> str:
    """Convierte *cursivas* simples en texto limpio preservando **negritas** para RichNote."""
    cleaned = re.sub(r"(?<!\*)\*([^\s*][^*]*?)\*(?!\*)", r"\1", text.strip())
    return cleaned.replace("`", "").strip()


def _sanitize_rich_reason(text: str, *, max_len: int = 220) -> str:
    """Limpia reason para el widget RichNote de Flutter (solo **negritas** cerradas)."""
    s = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text.strip())
    s = re.sub(r"^\s*¿?\s*por\s+qu[eé]\??\s*[:\-–—]?\s*", "", s, flags=re.IGNORECASE)
    lines = []
    for line in s.splitlines():
        cleaned_line = re.sub(r"^\s*(?:#{1,6}\s*|[-*•]\s+)", "", line).strip()
        if cleaned_line:
            lines.append(cleaned_line)
    s = " ".join(lines).replace("`", "")
    s = re.sub(r"\s{2,}", " ", s).strip()
    if len(s) > max_len:
        s = s[: max_len - 1].rstrip(" ,;:-") + "…"
    # RichNote hace text.split('**'): si queda un '**' impar, eliminamos el último suelto
    if s.count("**") % 2 == 1:
        idx = s.rfind("**")
        s = (s[:idx] + s[idx + 2 :]).strip()
    return s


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


def _parse_json_safe(text: str) -> dict[str, Any] | None:
    try:
        parsed = json.loads(_strip_json_fences(text))
        return parsed if isinstance(parsed, dict) else None
    except (json.JSONDecodeError, TypeError):
        return None


def _fmt_bal_amount(currency: str, raw_amount: str) -> str:
    try:
        val = float(Decimal(str(raw_amount)))
    except Exception:
        return f"{raw_amount} {currency}"
    if currency in _ARS_CODES:
        return f"{ars(val)} ({currency})"
    if currency in _USD_STABLECOINS:
        return f"{money(val)} ({currency})"
    return f"{raw_amount} {currency}"


@dataclass
class AgentRunResult:
    decision: str
    message: str
    reply: str = ""
    proposal: Optional[Proposal] = None
    synced_tx_id: Optional[str] = None
    agent_used: bool = False
    tools_used: list[dict[str, Any]] = field(default_factory=list)
    actions: list[dict[str, Any]] = field(default_factory=list)
    suggestions: list[str] = field(default_factory=list)


async def _execute_safe_tool(
    client: BeloMCPClient,
    name: str,
    raw_args: str | dict[str, Any] | None,
) -> tuple[str, dict[str, Any]]:
    """Ejecuta un tool permitido contra belo MCP y retorna (json_str, trace_item)."""
    if name not in _ALLOWED_TOOL_NAMES:
        err = {"error": f"Herramienta no permitida para el agente: {name}"}
        return json.dumps(err), {"tool": name, "ok": False, "summary": "bloqueada por política"}

    args: dict[str, Any] = {}
    if isinstance(raw_args, dict):
        args = raw_args
    elif isinstance(raw_args, str) and raw_args.strip():
        try:
            loaded = json.loads(raw_args)
            if isinstance(loaded, dict):
                args = loaded
        except json.JSONDecodeError:
            pass

    try:
        if name == "belo_list_transactions":
            requested_limit = int(args.get("limit") or 15)
            args = {**args, "limit": max(1, min(requested_limit, 15))}
        res = await client.call_tool(name, args or None)
        llm_payload: Any = res
        if name == "belo_get_balances":
            items = res.get("data", []) if isinstance(res, dict) else []
            summary = f"{len(items)} monedas consultadas"
            llm_payload = {
                "data": [
                    {
                        "currencyCode": b.get("currencyCode"),
                        "name": b.get("name"),
                        "available": b.get("available"),
                        "yield": (b.get("yield") or {}).get("totalYield"),
                        "earnedMonth": (b.get("earned") or {}).get("month"),
                    }
                    for b in items
                    if isinstance(b, dict)
                ]
            }
        elif name == "belo_list_transactions":
            items = res.get("data", []) if isinstance(res, dict) else []
            summary = f"{len(items)} movimientos leídos"
            compact_txs = []
            for t in items[:15]:
                if not isinstance(t, dict):
                    continue
                meta = t.get("metadata") or {}
                compact_txs.append({
                    "id": t.get("id"),
                    "type": t.get("type"),
                    "status": t.get("status"),
                    "amount": t.get("amount"),
                    "currency": t.get("currency"),
                    "createdAt": t.get("createdAt"),
                    "description": t.get("description"),
                    **({"category": meta["category"]} if isinstance(meta, dict) and "category" in meta else {}),
                    **({"rate": meta["rate"]} if isinstance(meta, dict) and "rate" in meta else {}),
                })
            llm_payload = {"data": compact_txs}
        elif name == "belo_list_vaults":
            items = res.get("data", []) if isinstance(res, dict) else []
            summary = f"{len(items)} bóvedas consultadas"
            llm_payload = {
                "data": [
                    {
                        "id": v.get("id"),
                        "currencyCode": v.get("currencyCode"),
                        "balance": v.get("balance"),
                        "rate": v.get("rate"),
                        "details": {
                            "name": (v.get("details") or {}).get("name"),
                            "goalAmount": (v.get("details") or {}).get("goalAmount"),
                        },
                    }
                    for v in items
                    if isinstance(v, dict)
                ]
            }
        else:
            price = res.get("price") if isinstance(res, dict) else None
            summary = f"cotización {price}" if price else "preview ok"
        return json.dumps(llm_payload, ensure_ascii=False), {"tool": name, "ok": True, "summary": summary}
    except BeloToolError as exc:
        first_line = str(exc).splitlines()[0]
        return (
            json.dumps({"error": first_line}, ensure_ascii=False),
            {"tool": name, "ok": False, "summary": first_line[:90]},
        )
    except Exception as exc:
        return (
            json.dumps({"error": f"Error consultando belo: {exc}"}, ensure_ascii=False),
            {"tool": name, "ok": False, "summary": "error de conexión"},
        )


def _deterministic_eval(
    *,
    rule: Optional[PlanRule],
    paused: bool,
    pesos_usd: float,
    dolares_usd: float,
    rate: float,
    goal_saved: float,
    pending_count: int,
    last_synced_tx_id: Optional[str],
    txs: list[Any],
    now: Optional[datetime] = None,
) -> tuple[Optional[Proposal], Optional[str], str]:
    """Evaluador determinista con engine.py (usado como guardrail y fallback sin LLM)."""
    if rule is None:
        return None, None, "Cuenta sincronizada con belo. No tenés un plan activo."
    if paused:
        return None, None, "Cuenta sincronizada con belo. Tu plan está en pausa."
    if pending_count > 0:
        return None, None, "Cuenta sincronizada con belo. Ya tenés una propuesta pendiente de aprobación."

    if rule.kind in _INCOME_RULE_KINDS:
        latest_deposit = next(
            (tx for tx in txs if tx.status == "success" and tx.type == "deposit" and tx.amount and tx.currency),
            None,
        )
        if latest_deposit is None or latest_deposit.id == last_synced_tx_id:
            return None, None, "Cuenta sincronizada con belo. Sin depósitos nuevos para proponer."
        if rule.kind == RuleKind.SAVE_GOAL and goal_saved >= rule.goal:
            return None, None, f"Ya llegaste a tu meta de {money(rule.goal)}: tu agente no aparta más."

        raw_amt = Decimal(latest_deposit.amount)
        rate_d = Decimal(str(rate))
        if latest_deposit.currency in _ARS_CODES and rate_d > 0:
            amt_usd = float(raw_amt / rate_d)
        elif latest_deposit.currency in _USD_STABLECOINS:
            amt_usd = float(raw_amt)
        else:
            amt_usd = 0.0

        if amt_usd <= 0:
            return None, None, "Cuenta sincronizada con belo."

        prop, saved = build_save_proposal(
            amount_usd=amt_usd,
            rule=rule,
            pesos_usd=pesos_usd,
            rate=rate,
            goal_saved=goal_saved,
            now=now,
        )
        if prop is None or saved <= 0:
            return None, None, "Detectamos un depósito en belo, pero tu colchón en pesos no deja guardar."
        return prop, latest_deposit.id, f"Detectamos un depósito en belo. Tu agente pide OK para guardar {money(saved)}."

    if rule.kind == RuleKind.BUY_ON_RATE and rate < rule.value:
        prop, amt = build_buy_on_rate_proposal(rule=rule, pesos_usd=pesos_usd, rate=rate, now=now)
        if prop is not None and amt > 0:
            return prop, None, f"El dólar en belo está debajo de tu objetivo. Tu agente pide OK por {money(amt)}."
    elif rule.kind == RuleKind.CONVERT_ON_RATE and rate < rule.value:
        prop, amt = build_convert_on_rate_proposal(rule=rule, dolares_usd=dolares_usd, rate=rate, now=now)
        if prop is not None and amt > 0:
            return prop, None, f"El dólar en belo está debajo de tu objetivo. Tu agente pide OK por {money(amt)}."
    elif rule.kind == RuleKind.YIELD_IDLE and dolares_usd > 0:
        prop, amt = build_yield_idle_proposal(
            rule=rule, dolares_usd=dolares_usd, days=int(rule.value), rate=rate, now=now
        )
        if prop is not None and amt > 0:
            return prop, None, f"Tu agente propone poner a rendir {money(amt)}."

    return None, None, "Cuenta sincronizada con belo. Por ahora no conviene mover plata."


def _build_actions_and_suggestions(
    *,
    question: str,
    reply: str,
    mode: str,
    rule: Optional[PlanRule],
    account_summary: dict[str, Any],
    account_context: dict[str, Any],
    screen_context: str | None = None,
) -> tuple[list[dict[str, Any]], list[str]]:
    """Genera acciones de UI seguras y sugerencias de seguimiento según contexto."""
    # Se decide por la pregunta (lo que el usuario quiere hacer): las respuestas son
    # largas y casi siempre mencionan "plan", "dólar" o "movimiento".
    text = question.lower()
    pending_count = int(account_context.get("pending_count", 0) or 0)
    rate = float(account_summary.get("rate", 1280) or 1280)
    actions: list[dict[str, Any]] = []
    seen_keys: set[str] = set()

    def add_action(label: str, kind: str, payload: dict[str, Any] | None = None) -> None:
        if len(actions) >= 3:
            return
        pl = payload or {}
        dedup_key = f"{kind}:{json.dumps(pl, sort_keys=True)}"
        if dedup_key in seen_keys:
            return
        seen_keys.add(dedup_key)
        actions.append({"label": label, "kind": kind, "payload": pl})

    if pending_count > 0 and any(
        w in text for w in ("aprob", "propuesta", "pendiente", "hola", "buenas", "qué hago", "que hago")
    ):
        add_action(
            f"Revisar {pending_count} propuesta pendiente" if pending_count == 1 else f"Revisar {pending_count} propuestas",
            "navigate",
            {"path": "/aprobar"},
        )

    if any(w in text for w in ("habría pasado", "habria pasado", "hubiera pasado", "qué pasaría", "que pasaria", "si hubiera", "si guardaba", "si compraba")):
        from .interpreter import parse_plan_fallback as _ppf

        guessed = _ppf(question)
        if guessed is not None:
            add_action("Ver la simulación completa", "simulate_rule", {"rule": guessed.canonical_dict()})

    if any(w in text for w in ("paus", "reanud", "frenar", "detener")):
        add_action("Ir a mis planes", "navigate", {"path": "/planes"})
        return actions[:3], [
            "¿Qué pasa con mis propuestas si pauso?",
            "¿Cómo creo una variante de mi plan?",
            "¿Cuánto gasté el último mes?",
        ]

    if any(w in text for w in ("meta", "objetivo", "viaj", "juntar", "auto", "emergencia")):
        add_action("Armar un objetivo con IA", "open_goal")

    if any(w in text for w in ("rend", "vault", "bóveda", "boveda", "tasa", "parada")):
        add_action(
            "Simular poner saldo a rendir",
            "simulate_rule",
            {"rule": PlanRule(kind=RuleKind.YIELD_IDLE, value=7, limit=500, cushion=200000, goal=0).canonical_dict()},
        )
    elif any(w in text for w in ("cotiz", "dólar", "dolar", "swap", "barato", "baja")):
        target_rate = int(max(1000, min(1500, round(rate * 0.97 / 10) * 10)))
        add_action(
            f"Simular compra si baja de {dots(target_rate)}",
            "simulate_rule",
            {"rule": PlanRule(kind=RuleKind.BUY_ON_RATE, value=target_rate, limit=500, cushion=200000, goal=0).canonical_dict()},
        )
    elif any(
        w in text
        for w in (
            "ahorr",
            "regla",
            "rama",
            "simul",
            "plan",
            "cobro",
            "sueldo",
            "millonari",
            "arranc",
            "empez",
            "consej",
            "suger",
            "invert",
            "crecer",
            "hacer con",
            "poquito",
            "poco",
            "centav",
            "0,03",
            "0.03",
        )
    ):
        if rule is not None:
            add_action("Simular mi plan actual", "simulate_rule", {"rule": rule.canonical_dict()})
        else:
            add_action(
                "Simular compra mensual (US$20)",
                "simulate_rule",
                {"rule": PlanRule(kind=RuleKind.BUY_MONTHLY, value=20, limit=500, cushion=200000, goal=0).canonical_dict()},
            )
            add_action(
                "Simular guardar el 25 %",
                "simulate_rule",
                {"rule": PlanRule(kind=RuleKind.SAVE_PCT, value=25, limit=500, cushion=200000, goal=0).canonical_dict()},
            )
        add_action("Armar un objetivo con IA", "open_goal")

    if any(w in text for w in ("historial", "movimiento", "gast", "transac", "cobré", "cobre")):
        add_action("Ver historial en Ramas", "navigate", {"path": "/historial"})

    if mode != "belo" and (
        mode == "live"
        or any(w in text for w in ("belo", "conectar", "vincular", "real", "oauth", "demo"))
    ):
        add_action("Conectar mi cuenta Belo", "open_belo")

    if not actions:
        if rule is None:
            add_action("Crear mi primer plan", "navigate", {"path": "/plan/nuevo"})
        else:
            add_action("Ver mis planes", "navigate", {"path": "/planes"})
        if mode != "belo":
            add_action("Conectar mi cuenta Belo", "open_belo")

    suggestions: list[str] = []
    if mode == "live":
        suggestions = [
            "¿Cómo conecto mi cuenta real de Belo?",
            "¿Cómo funciona Ramas paso a paso?",
            "Sugerime un plan para ahorrar todos los meses",
        ]
    elif any(w in text for w in ("bóveda", "boveda", "vault", "rend", "tasa")):
        suggestions = [
            "¿Cuáles fueron mis últimos movimientos?",
            "¿A cuánto cotiza el USDT hoy?",
            "¿Cómo pongo a rendir dólares con una rama?",
        ]
    elif any(w in text for w in ("ramas", "funciona", "aprob", "simulador", "regla")):
        suggestions = [
            "¿Qué saldo y tasas tengo hoy?",
            "¿Qué me conviene según mi plan actual?",
            "¿Cómo armo un plan para una meta en dólares?",
        ]
    else:
        suggestions = [
            "¿Qué tasas pagan mis bóvedas?",
            "Mostrame mis últimos movimientos",
            "¿Cómo se aprueban las propuestas?",
        ]

    if screen_context and "/aprobar" in screen_context and pending_count > 0:
        suggestions = [
            "¿Por qué se generó mi propuesta pendiente?",
            "¿Qué pasa si cambia el dólar antes de aprobar?",
            "¿Cómo funciona el colchón en pesos?",
        ]

    return actions[:3], suggestions[:3]


class BeloAgent:
    """Agente IA sobre DeepSeek + herramientas seguras de belo_mcp."""

    def __init__(
        self,
        settings: Settings,
        llm_transport: Optional[httpx.AsyncBaseTransport] = None,
    ) -> None:
        self.settings = settings
        self._llm_transport = llm_transport

    def _describe_llm_error(self, exc: Exception) -> tuple[str, str]:
        """Devuelve (detalle_seguro_para_log, pista_para_usuario) sin filtrar secretos."""
        def _redact(text: str) -> str:
            return re.sub(r"sk-[A-Za-z0-9_-]+", "sk-***", text)

        if isinstance(exc, httpx.HTTPStatusError):
            status = exc.response.status_code
            hints = {
                400: "la solicitud a DeepSeek fue rechazada (HTTP 400)",
                401: "la API key de DeepSeek fue rechazada (HTTP 401)",
                402: "la cuenta de DeepSeek no tiene saldo suficiente (HTTP 402)",
                404: "el modelo o endpoint de DeepSeek no existe (HTTP 404)",
                429: "se superó el límite de pedidos de DeepSeek (HTTP 429)",
            }
            user_hint = hints.get(
                status,
                f"DeepSeek devolvió error del servidor (HTTP {status})"
                if status >= 500
                else f"DeepSeek devolvió HTTP {status}",
            )
            raw_body = _redact(exc.response.text.strip().replace("\n", " "))[:180]
            log_detail = f"HTTP {status}: {raw_body}" if raw_body else f"HTTP {status}"
            return log_detail, user_hint

        if isinstance(exc, httpx.TimeoutException):
            return (
                f"{type(exc).__name__} tras {self.settings.agent_timeout_seconds}s",
                "DeepSeek tardó demasiado en responder (timeout)",
            )

        if isinstance(exc, httpx.RequestError):
            msg = _redact(str(exc)) or "error de red"
            return f"{type(exc).__name__}: {msg}", "no hubo conexión de red con DeepSeek"

        msg = _redact(repr(exc))[:180]
        return f"{type(exc).__name__}: {msg}", f"error interno ({type(exc).__name__})"

    async def _run_tool_loop(
        self,
        *,
        client: Optional[BeloMCPClient],
        system_prompt: str,
        user_prompt: str,
        history: list[dict[str, str]] | None = None,
        max_budget: float | None = None,
    ) -> tuple[str, list[dict[str, Any]]]:
        url = f"{self.settings.deepseek_base_url.rstrip('/')}/chat/completions"
        headers = {
            "Authorization": f"Bearer {self.settings.deepseek_api_key}",
            "Content-Type": "application/json",
        }
        messages: list[dict[str, Any]] = [{"role": "system", "content": system_prompt}]
        if history:
            for item in history[-20:]:
                role = item.get("role")
                content = str(item.get("content") or "").strip()
                if role in ("user", "assistant") and content:
                    messages.append({"role": role, "content": content})
        messages.append({"role": "user", "content": user_prompt})

        traces: list[dict[str, Any]] = []
        max_steps = 1 if client is None else max(1, self.settings.agent_max_steps)
        configured = float(self.settings.agent_timeout_seconds)
        budget = max(0.5, min(configured, max_budget) if max_budget is not None else configured)
        deadline = time.monotonic() + budget

        async with httpx.AsyncClient(
            timeout=budget,
            transport=self._llm_transport,
        ) as http:
            for step in range(max_steps):
                remaining = deadline - time.monotonic()
                if remaining <= 0.5:
                    raise httpx.ReadTimeout(f"Tiempo total agotado ({budget:.1f}s)")
                body: dict[str, Any] = {
                    "model": self.settings.deepseek_model,
                    "temperature": 0.1,
                    "messages": messages,
                }
                if client is not None:
                    body["tools"] = list(_ALLOWED_TOOLS)
                    body["tool_choice"] = "auto" if step < max_steps - 1 else "none"

                resp = await http.post(
                    url,
                    headers=headers,
                    json=body,
                    timeout=max(1.0, remaining),
                )
                resp.raise_for_status()
                data = resp.json()
                msg = data["choices"][0]["message"]
                tool_calls = msg.get("tool_calls") or []

                if not tool_calls or client is None:
                    return str(msg.get("content") or ""), traces

                messages.append({
                    "role": "assistant",
                    "content": msg.get("content") or "",
                    "tool_calls": tool_calls,
                })

                for tc in tool_calls:
                    fn = tc.get("function") or {}
                    tool_name = str(fn.get("name") or "")
                    result_str, trace = await _execute_safe_tool(
                        client, tool_name, fn.get("arguments")
                    )
                    traces.append(trace)
                    messages.append({
                        "role": "tool",
                        "tool_call_id": str(tc.get("id") or tool_name),
                        "content": result_str,
                    })

        return "", traces

    async def analyze(
        self,
        *,
        client: BeloMCPClient,
        bridge: BeloRamasBridge,
        rule: Optional[PlanRule],
        paused: bool,
        goal_saved: float,
        pending_count: int,
        last_synced_tx_id: Optional[str],
        pesos_usd: float,
        dolares_usd: float,
        rate: float,
        recent_history: list[dict[str, Any]] | None = None,
        data_source: str = "en vivo (Belo conectado)",
    ) -> AgentRunResult:
        """
        Analiza el estado en belo (real o simulado) y decide si proponer un movimiento.
        Si DeepSeek está configurado lo usa con tool-calling; cualquier monto
        propuesto se valida siempre con engine.py antes de emitirse.
        """
        txs = await bridge.tools.list_transactions(limit=10)
        det_prop, det_tx_id, det_msg = _deterministic_eval(
            rule=rule,
            paused=paused,
            pesos_usd=pesos_usd,
            dolares_usd=dolares_usd,
            rate=rate,
            goal_saved=goal_saved,
            pending_count=pending_count,
            last_synced_tx_id=last_synced_tx_id,
            txs=txs,
            now=utc_now(),
        )

        if not self.settings.has_deepseek:
            return AgentRunResult(
                decision="propose" if det_prop is not None else "wait",
                message=det_msg,
                proposal=det_prop,
                synced_tx_id=det_tx_id,
                agent_used=False,
                tools_used=[],
            )

        context_payload = {
            "data_source": data_source,
            "active_rule": rule.canonical_dict() if rule else None,
            "rule_title": rule.title if rule else None,
            "paused": paused,
            "goal_saved_usd": goal_saved,
            "pending_proposals_count": pending_count,
            "last_synced_tx_id": last_synced_tx_id,
            "cached_rate": rate,
            "recent_history_titles": [
                {"title": h.get("title"), "status": h.get("status")}
                for h in (recent_history or [])[:5]
            ],
        }
        user_prompt = (
            "Analizá la cuenta actual en belo usando las herramientas disponibles y "
            "decidí si corresponde proponer una operación según este contexto:\n"
            f"{json.dumps(context_payload, ensure_ascii=False)}"
        )

        try:
            raw_reply, traces = await self._run_tool_loop(
                client=client,
                system_prompt=_ANALYZE_SYSTEM_PROMPT,
                user_prompt=user_prompt,
            )
            parsed = _parse_json_safe(raw_reply)
        except Exception as exc:
            log_detail, _ = self._describe_llm_error(exc)
            logger.warning("Fallo en BeloAgent.analyze (%s), usando fallback determinista", log_detail)
            return AgentRunResult(
                decision="propose" if det_prop is not None else "wait",
                message=det_msg,
                proposal=det_prop,
                synced_tx_id=det_tx_id,
                agent_used=False,
                tools_used=[],
            )

        if parsed is None:
            return AgentRunResult(
                decision="propose" if det_prop is not None else "wait",
                message=det_msg,
                proposal=det_prop,
                synced_tx_id=det_tx_id,
                agent_used=bool(traces),
                tools_used=traces,
            )

        llm_decision = str(parsed.get("decision") or "wait").lower()
        llm_reason = _sanitize_rich_reason(str(parsed.get("reason") or ""))
        llm_message = str(parsed.get("message") or "").strip()

        # Guardrail financiero: solo se emite Proposal si la matemática determinista
        # también valida que cumple rule + limit + cushion + goal + pending == 0.
        if llm_decision == "propose" and det_prop is not None:
            if llm_reason:
                det_prop = det_prop.model_copy(update={"reason": llm_reason})
            return AgentRunResult(
                decision="propose",
                message=llm_message or det_msg,
                proposal=det_prop,
                synced_tx_id=det_tx_id,
                agent_used=True,
                tools_used=traces,
            )

        if det_prop is not None and llm_decision != "wait":
            return AgentRunResult(
                decision="propose",
                message=det_msg,
                proposal=det_prop,
                synced_tx_id=det_tx_id,
                agent_used=True,
                tools_used=traces,
            )

        return AgentRunResult(
            decision="wait",
            message=llm_message or llm_reason or det_msg,
            proposal=None,
            synced_tx_id=None,
            agent_used=True,
            tools_used=traces,
        )

    async def _answer_without_llm(
        self,
        *,
        client: Optional[BeloMCPClient],
        question: str,
        rule: Optional[PlanRule],
        paused: bool,
        account_summary: dict[str, Any],
        mode: str,
        account_context: dict[str, Any],
        error_hint: str | None = None,
    ) -> tuple[str, list[dict[str, Any]]]:
        """Genera una respuesta determinista rica usando herramientas seguras de lectura."""
        q = question.strip().lower()
        traces: list[dict[str, Any]] = []
        plan_txt = rule.title if rule else "sin plan activo"
        if paused and rule:
            plan_txt += " (en pausa)"

        def _reply(body: str) -> tuple[str, list[dict[str, Any]]]:
            if error_hint:
                return f"No pude usar el asistente IA en este momento ({error_hint}), pero te respondo:\n\n{body}", traces
            return body, traces

        # 0) Saludo: qué puede hacer el asistente (sin volcar datos).
        if re.fullmatch(r"\s*(hola|holi|buenas|buen d[ií]a|buenas tardes|buenas noches|hey|qu[eé] tal)[\s!.?¡¿]*", q):
            return _reply(
                "¡Hola! Soy tu asistente de Ramas. Puedo ayudarte con:\n"
                "• **Tu plata**: saldos, cuánto gastaste o cobraste, bóvedas y rendimientos.\n"
                "• **Planes**: armar uno con tus palabras, juntar para una meta o comparar ideas en el simulador.\n"
                "• **La app**: cómo funcionan las ramas, cómo aprobar o pausar.\n"
                "Nunca muevo plata: todo pasa por tu **Aprobar**."
            )

        if any(w in q for w in ("qué es una rama", "que es una rama", "qué es rama", "que es rama")):
            return _reply(
                "Una **rama** es una regla automática para tu plata, por ejemplo *guardar el 30 % de cada cobro en dólares*. "
                "Antes de activarla la probás con tus últimos 6 meses, y podés crear **variantes** (otras ramas) para compararlas. "
                "Cuando se cumple, tu agente te propone el movimiento y vos decidís."
            )

        if any(w in q for w in ("paus", "frenar", "freno", "detener", "desactivar")):
            state = "Tu plan ya está **en pausa**." if paused else (f"Tu plan activo es **{plan_txt}**." if rule else "Hoy no tenés un plan activo.")
            return _reply(
                f"{state} Para pausarlo o reanudarlo andá a **Planes → Pausar mi plan** (o desde Historial). "
                "En pausa, tu agente no propone nada y las propuestas pendientes se cancelan. No se mueve plata."
            )

        # 1) Preguntas de ayuda sobre el funcionamiento de Ramas
        if any(w in q for w in ("cómo funciona", "como funciona", "qué es ramas", "que es ramas", "cómo empiezo", "como empiezo")):
            body = (
                "**Ramas** convierte reglas simples en propuestas automáticas sobre tu cuenta:\n"
                "1. Creás una **rama** escribiendo qué querés hacer (o eligiendo un objetivo).\n"
                "2. La simulás contra tus últimos 6 meses (**Lo que hiciste** vs **Con este plan**) antes de activarla.\n"
                "3. Cuando se cumple tu regla, te preparamos una propuesta en **Aprobar**. **Nada se mueve sin tu OK.**"
            )
            if error_hint:
                return f"No pude usar el asistente IA en este momento ({error_hint}), pero te resumo:\n\n{body}", traces
            return body, traces

        if any(w in q for w in ("qué son las ramas", "que son las ramas", "tipos de plan", "reglas disponibles", "7 reglas")):
            body = (
                "Las **ramas** son reglas financieras automáticas con tope por operación y colchón intocable en pesos. "
                "Tenés 7 opciones: guardar un **%** de cada cobro, guardar un **monto fijo**, **poner a rendir** lo que no usás en X días, "
                "**comprar dólares** o **pasar a pesos** si baja de cierta cotización, **compra mensual fija**, o ahorrar un % hasta una **meta**."
            )
            return (f"No pude usar el asistente IA ({error_hint}), pero {body}" if error_hint else body), traces

        if any(w in q for w in ("aprueban", "aprobar", "propuesta", "mueve plata", "seguridad", "cancel")):
            pending = int(account_context.get("pending_count", 0) or 0)
            pend_note = f" Hoy tenés **{pending}** pendiente de aprobación." if pending > 0 else " Hoy no tenés propuestas pendientes."
            body = (
                "Cada vez que se dispara tu plan, el agente arma una propuesta con monto exacto, cotización y vencimiento. "
                "Solo se ejecuta cuando tocás **Aprobar** (si el dólar varía más de 1 %, se cancela y arma una nueva). "
                "El chat nunca ejecuta transferencias ni swaps por su cuenta." + pend_note
            )
            return (f"No pude usar el asistente IA ({error_hint}), pero te explico:\n\n{body}" if error_hint else body), traces

        if any(w in q for w in ("simulador", "simular", "lo que hiciste", "escenarios")):
            body = (
                "El **simulador** compara los últimos 6 meses entre **Lo que hiciste** (sin regla) y **Con este plan**, "
                "mostrando 3 escenarios distintos según la evolución del dólar y tus ingresos antes de que actives nada."
            )
            return (f"No pude usar el asistente IA ({error_hint}), pero {body}" if error_hint else body), traces

        if any(w in q for w in ("conecto belo", "conectar belo", "vincular belo", "oauth", "belotag")):
            status_txt = "Tu cuenta ya está conectada a belo." if mode == "belo" else "Todavía no vinculaste tu cuenta real de belo."
            body = (
                f"{status_txt} Podés conectarla desde **Conectar Belo** con autorización segura OAuth: "
                "Ramas lee tus saldos, bóvedas y movimientos, y solo ejecuta swaps cuando aprobás una propuesta."
            )
            return (f"No pude usar el asistente IA ({error_hint}), pero {body}" if error_hint else body), traces

        # 1b) "¿Qué hubiera pasado si…?": interpreta el plan y lo simula con el dólar real.
        if any(w in q for w in ("habría pasado", "habria pasado", "hubiera pasado", "qué pasaría", "que pasaria", "cómo me habría ido", "como me habria ido", "si hubiera", "si guardaba", "si compraba")):
            sim_rule = parse_plan_fallback(question)
            if sim_rule is not None:
                sim = simulate_plan(sim_rule)
                why = f" {sim.insights[0]}" if sim.insights and sim.active_months else ""
                return _reply(f"Probé **{sim_rule.title}** con tus últimos 6 meses. {sim.summary}{why}")

        # 2) Preguntas de plata: se responde lo que se preguntó (no un volcado genérico).
        rate = float(account_summary.get("rate", 1280) or 1280)
        is_live_data = mode == "belo"
        source = "tu cuenta de belo" if is_live_data else ("tu cuenta simulada" if mode == "demo" else "tu cuenta")

        def has(*words: str) -> bool:
            return any(w in q for w in words)

        wants_spend = has("gast", "gasto", "en qué se me va", "en que se me va", "consumo")
        wants_income = has("cobr", "ingres", "sueldo", "me pagaron", "entró", "entro plata")
        wants_vaults = has("vault", "bóveda", "boveda", "rend", "tasa", "apy", "interés", "interes")
        wants_moves = has("movimiento", "transac", "historial", "últim", "ultim")
        wants_rate = has("cotiz", "precio del d", "a cuánto", "a cuanto", "dólar hoy", "dolar hoy")
        wants_buy = has("conviene", "comprar d", "compro d", "dolariz", "invert", "inflaci")
        wants_goal = has("ahorrar para", "juntar", "viaje", "meta", "objetivo", "fondo de emergencia")
        wants_balance = has("saldo", "cuánto tengo", "cuanto tengo", "mi plata", "balance", "resumen", "dólares tengo", "dolares tengo", "patrimonio")

        async def _txs() -> list[dict[str, Any]]:
            if client is None:
                return []
            raw, trace = await _execute_safe_tool(client, "belo_list_transactions", {"limit": 100})
            traces.append(trace)
            data = (_parse_json_safe(raw) or {}).get("data")
            return data if isinstance(data, list) else []

        def _usd(amount: Any, currency: str) -> float | None:
            try:
                val = abs(float(Decimal(str(amount))))
            except Exception:
                return None
            if currency in _ARS_CODES:
                return val / rate if rate else None
            if currency in _USD_STABLECOINS:
                return val
            return None  # cripto: sin precio confiable acá

        def _recent(items: list[dict[str, Any]], days: int = 30) -> list[dict[str, Any]]:
            limit = datetime.now(timezone.utc) - timedelta(days=days)
            out = []
            for t in items:
                try:
                    created = datetime.fromisoformat(str(t.get("createdAt", "")).replace("Z", "+00:00"))
                except ValueError:
                    continue
                if created >= limit and t.get("status") == "success":
                    out.append(t)
            return out

        _CATS = {
            "vivienda": "alquiler", "supermercado": "súper", "servicios": "servicios",
            "transporte": "transporte", "gastronomia": "salidas y comida", "suscripciones": "suscripciones",
            "compras": "compras", "farmacia": "farmacia", "viajes": "viajes", "transferencia": "transferencias",
            "ahorro": "ahorro",
        }

        if wants_spend and client is not None:
            out = [t for t in _recent(await _txs()) if t.get("type") in ("withdrawal", "transfer", "pix_payout")]
            by_cat: dict[str, float] = {}
            for t in out:
                usd = _usd(t.get("amount"), str(t.get("currency", "")))
                if usd is None:
                    continue
                cat = _CATS.get(str((t.get("metadata") or {}).get("category", "")), "otros")
                by_cat[cat] = by_cat.get(cat, 0.0) + usd
            total = sum(by_cat.values())
            if total <= 0:
                return _reply(f"En los últimos 30 días no veo gastos en {source}.")
            top = sorted(by_cat.items(), key=lambda kv: kv[1], reverse=True)[:4]
            lines = "\n".join(f"• **{name}**: {money(round(v))} ({round(v / total * 100)} %)" for name, v in top)
            return _reply(
                f"En los últimos 30 días gastaste unos **{money(round(total))}** "
                f"({ars(round(total * rate))}) en {len(out)} movimientos. Lo que más pesó:\n{lines}"
            )

        if wants_income and client is not None:
            ins = [t for t in _recent(await _txs()) if t.get("type") == "deposit"]
            total = sum(v for t in ins if (v := _usd(t.get("amount"), str(t.get("currency", "")))) is not None)
            if not ins:
                return _reply(f"En los últimos 30 días no veo cobros en {source}.")
            last = ins[0]
            return _reply(
                f"En los últimos 30 días te entraron **{money(round(total))}** en {len(ins)} cobro(s). "
                f"El último: {last.get('description') or 'cobro'} por "
                f"**{_fmt_bal_amount(str(last.get('currency', '')), str(last.get('amount', '0')))}**."
            )

        if wants_vaults and client is not None:
            raw_v, trace_v = await _execute_safe_tool(client, "belo_list_vaults", {})
            traces.append(trace_v)
            v_items = (_parse_json_safe(raw_v) or {}).get("data")
            v_items = v_items if isinstance(v_items, list) else []
            if not v_items:
                return _reply("No tenés bóvedas con saldo en este momento.")
            lines, total = [], 0.0
            for v in v_items[:5]:
                details = v.get("details") or {}
                name = details.get("name") or f"Bóveda {v.get('currencyCode', '')}"
                ccy = str(v.get("currencyCode", ""))
                usd = _usd(v.get("balance"), ccy)
                total += usd or 0.0
                lines.append(
                    f"• **{name}**: {_fmt_bal_amount(ccy, str(v.get('balance', '0')))}"
                    + (f", rinde {v.get('rate')} anual" if v.get("rate") else "")
                )
            return _reply(
                f"Tenés **{len(v_items)} bóvedas** (unos **{money(round(total))}** en pesos y dólares, sin contar cripto):\n" + "\n".join(lines)
            )

        if wants_moves and client is not None:
            items = (await _txs())[:5]
            if not items:
                return _reply(f"Todavía no hay movimientos en {source}.")
            lines = [
                f"• {t.get('description') or t.get('type') or 'Movimiento'}: "
                f"**{_fmt_bal_amount(str(t.get('currency', '')), str(t.get('amount', '0')))}**"
                + (" · pendiente" if t.get("status") == "pending" else "")
                for t in items
            ]
            return _reply("Tus últimos movimientos:\n" + "\n".join(lines))

        price_txt = None
        if (wants_rate or wants_buy) and client is not None:
            raw_sw, trace_sw = await _execute_safe_tool(
                client,
                "belo_preview_swap",
                {"pairCode": "USDT/ARGt", "quoteAmount": "100.00", "quoteCurrency": "USDT", "type": "BUY"},
            )
            traces.append(trace_sw)
            price = (_parse_json_safe(raw_sw) or {}).get("price")
            if price:
                try:
                    price_txt = dots(float(price))
                except ValueError:
                    price_txt = str(price)

        if wants_buy:
            plan_line = f" Tu plan actual es **{plan_txt}**." if rule else ""
            return _reply(
                (f"Hoy 1 dólar (USDT) cotiza **${price_txt}**. " if price_txt else "")
                + "No te doy recomendaciones de inversión, pero sí podés **probar ideas sin mover plata**: "
                "por ejemplo *comprar dólares si baja de cierta cotización* o *comprar un monto fijo todos los meses*, "
                "y ver en el simulador cómo te habría ido con tus últimos 6 meses." + plan_line
            )

        if wants_rate and price_txt:
            return _reply(f"Hoy 1 dólar (USDT) cotiza **${price_txt}** en belo (solo consulta, no se movió plata).")

        if wants_goal:
            return _reply(
                "Para juntar para algo, usá **Quiero juntar para algo**: me decís cuánto y para cuándo "
                "(ej.: *US$3.000 en 10 meses para un viaje*), hago las cuentas con tus cobros y gastos, "
                "te muestro 2 o 3 caminos y los comparás antes de activar. Si la meta no entra en lo que te sobra por mes, te aviso."
            )

        if has("millonari", "rico", "arranc", "empez", "consej", "suger"):
            total_usd = (
                float(account_summary.get("pesos", 0))
                + float(account_summary.get("dolares", 0))
                + float(account_summary.get("rendimiento", 0))
            )
            return _reply(
                f"Hoy tu patrimonio en {source} suma **{money(round(total_usd, 2))}** y tu plan es **{plan_txt}**. "
                "La clave no es adivinar un golpe de suerte, sino la constancia: podés probar en el simulador **guardar un % de cada cobro** "
                "o **armar una meta concreta** para ver cómo crece mes a mes sin arriesgar tu colchón."
            )

        # Saldos: si lo preguntó, o si no entendí qué quería (con aviso).
        snapshot = (
            f"{money(account_summary['pesos'])} en pesos, {money(account_summary['dolares'])} en dólares "
            f"y {money(account_summary['rendimiento'])} en rendimiento (1 US$ = ${dots(rate)})"
        )
        if wants_balance and client is not None:
            raw_bal, trace_bal = await _execute_safe_tool(client, "belo_get_balances", {})
            traces.append(trace_bal)
            bal_items = (_parse_json_safe(raw_bal) or {}).get("data")
            bal_items = bal_items if isinstance(bal_items, list) else []
            pesos = [b for b in bal_items if str(b.get("currencyCode")) in _ARS_CODES]
            stables = [b for b in bal_items if str(b.get("currencyCode")) in _USD_STABLECOINS]
            crypto = [b for b in bal_items if b not in pesos and b not in stables and float(b.get("available") or 0) > 0]
            lines = []
            for b in pesos:
                lines.append(f"• **Pesos**: {_fmt_bal_amount(str(b['currencyCode']), str(b.get('available', '0')))}")
            if stables:
                st_total = sum(_usd(b.get("available"), str(b["currencyCode"])) or 0 for b in stables)
                detail = ", ".join(f"{b['currencyCode']} {money(round(float(b.get('available') or 0)))}" for b in stables)
                lines.append(f"• **Dólares**: {money(round(st_total))} ({detail})")
            if crypto:
                lines.append("• **Cripto**: " + ", ".join(f"{b.get('available')} {b['currencyCode']}" for b in crypto))
            if lines:
                return _reply(f"En {source} tenés:\n" + "\n".join(lines) + f"\n\nEn Ramas: {snapshot}.")
        if wants_balance:
            return _reply(f"Hoy tenés {snapshot}.")

        return _reply(
            "No estoy seguro de haber entendido. Puedo contarte **cuánto gastaste o cobraste**, "
            "**tus saldos y bóvedas**, ayudarte a **armar un plan o una meta**, o explicarte **cómo funciona Ramas**. "
            "¿Sobre qué querés saber?"
        )

    async def ask(
        self,
        *,
        client: Optional[BeloMCPClient],
        question: str,
        rule: Optional[PlanRule],
        paused: bool,
        account_summary: dict[str, Any],
        history: list[dict[str, str]] | None = None,
        screen_context: str | None = None,
        mode: str = "demo",
        account_context: dict[str, Any] | None = None,
        data_source: str | None = None,
    ) -> AgentRunResult:
        """Responde preguntas en español rioplatense con soporte multi-turno y acciones."""
        ctx_extra = account_context or {}
        resolved_source = data_source or (
            "cuenta Ramas sin Belo conectado"
            if client is None
            else ("en vivo (Belo conectado)" if mode == "belo" else "simulada (cuenta demo / Belo simulado)")
        )

        actions, suggestions = _build_actions_and_suggestions(
            question=question,
            reply="",
            mode=mode,
            rule=rule,
            account_summary=account_summary,
            account_context=ctx_extra,
            screen_context=screen_context,
        )

        if not self.settings.has_deepseek:
            reply, traces = await self._answer_without_llm(
                client=client,
                question=question,
                rule=rule,
                paused=paused,
                account_summary=account_summary,
                mode=mode,
                account_context=ctx_extra,
            )
            actions, suggestions = _build_actions_and_suggestions(
                question=question,
                reply=reply,
                mode=mode,
                rule=rule,
                account_summary=account_summary,
                account_context=ctx_extra,
                screen_context=screen_context,
            )
            return AgentRunResult(
                decision="reply",
                message=reply,
                reply=reply,
                agent_used=False,
                tools_used=traces,
                actions=actions,
                suggestions=suggestions,
            )

        full_context = {
            "mode": mode,
            "data_source": resolved_source,
            "screen_context": screen_context,
            "account_summary": account_summary,
            "active_rule": rule.canonical_dict() if rule else None,
            "rule_title": rule.title if rule else None,
            "paused": paused,
            **ctx_extra,
        }
        prompt = (
            f"Contexto actual de la cuenta en Ramas ({resolved_source}): "
            f"{json.dumps(full_context, ensure_ascii=False)}\n\n"
            f"Pregunta actual del usuario: {question}"
        )
        try:
            reply_text, traces = await self._run_tool_loop(
                client=client,
                system_prompt=_ASK_SYSTEM_PROMPT,
                user_prompt=prompt,
                history=history,
                max_budget=15.0,
            )
            clean_reply = _clean_chat_markdown(reply_text)
            if not clean_reply:
                fallback_reply, fallback_traces = await self._answer_without_llm(
                    client=client,
                    question=question,
                    rule=rule,
                    paused=paused,
                    account_summary=account_summary,
                    mode=mode,
                    account_context=ctx_extra,
                )
                actions, suggestions = _build_actions_and_suggestions(
                    question=question,
                    reply=fallback_reply,
                    mode=mode,
                    rule=rule,
                    account_summary=account_summary,
                    account_context=ctx_extra,
                    screen_context=screen_context,
                )
                return AgentRunResult(
                    decision="reply",
                    message=fallback_reply,
                    reply=fallback_reply,
                    agent_used=False,
                    tools_used=traces or fallback_traces,
                    actions=actions,
                    suggestions=suggestions,
                )
            actions, suggestions = _build_actions_and_suggestions(
                question=question,
                reply=clean_reply,
                mode=mode,
                rule=rule,
                account_summary=account_summary,
                account_context=ctx_extra,
                screen_context=screen_context,
            )
            return AgentRunResult(
                decision="reply",
                message=clean_reply,
                reply=clean_reply,
                agent_used=True,
                tools_used=traces,
                actions=actions,
                suggestions=suggestions,
            )
        except Exception as exc:
            log_detail, user_hint = self._describe_llm_error(exc)
            logger.warning("Fallo en BeloAgent.ask (%s), devolviendo resumen local", log_detail)
            reply, traces = await self._answer_without_llm(
                client=client,
                question=question,
                rule=rule,
                paused=paused,
                account_summary=account_summary,
                mode=mode,
                account_context=ctx_extra,
                error_hint=user_hint,
            )
            actions, suggestions = _build_actions_and_suggestions(
                question=question,
                reply=reply,
                mode=mode,
                rule=rule,
                account_summary=account_summary,
                account_context=ctx_extra,
                screen_context=screen_context,
            )
            return AgentRunResult(
                decision="reply",
                message=reply,
                reply=reply,
                agent_used=False,
                tools_used=traces,
                actions=actions,
                suggestions=suggestions,
            )
