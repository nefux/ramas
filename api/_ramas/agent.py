"""
Agente IA de Ramas con tool-calling sobre belo_mcp.

Usa DeepSeek (`/chat/completions` con `tools`) dandole acceso EXCLUSIVO a las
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
from datetime import datetime
from decimal import Decimal
from typing import Any, Optional

import httpx

from belo_mcp import BeloMCPClient, BeloRamasBridge, BeloToolError, BeloTools

from .config import Settings
from .engine import (
    build_buy_on_rate_proposal,
    build_convert_on_rate_proposal,
    build_save_proposal,
    build_yield_idle_proposal,
    utc_now,
)
from .money import money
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
            "description": "Obtiene los saldos disponibles en belo por moneda (ARGt=pesos argentinos, USDT, USDC, BTC, etc.) y tasas de rendimiento.",
            "parameters": {"type": "object", "properties": {}, "additionalProperties": False},
        },
    },
    {
        "type": "function",
        "function": {
            "name": "belo_list_transactions",
            "description": "Lista movimientos recientes de la cuenta belo (depósitos, swaps, transferencias).",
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
            "description": "Cotiza una conversión entre USDT y ARGt sin mover plata real.",
            "parameters": {
                "type": "object",
                "properties": {
                    "pairCode": {"type": "string", "description": "Ej: USDT/ARGt"},
                    "quoteAmount": {"type": "string", "description": "Monto decimal como string, ej: 10.00"},
                    "quoteCurrency": {"type": "string", "description": "Ej: USDT o ARGt"},
                    "type": {"type": "string", "enum": ["BUY", "SELL"]},
                },
                "required": ["pairCode", "quoteAmount", "quoteCurrency", "type"],
            },
        },
    },
)

_ALLOWED_TOOL_NAMES = {t["function"]["name"] for t in _ALLOWED_TOOLS}

_ANALYZE_SYSTEM_PROMPT = """Sos el Agente financiero de Ramas conectado a la cuenta real de belo del usuario.
Tu rol es:
1. Consultar las herramientas de belo que necesites (balances, transacciones recientes, vaults o preview_swap).
2. Evaluar el plan activo del usuario (`rule`) y las propuestas pendientes.
3. Responder ÚNICAMENTE con un objeto JSON válido con esta estructura exacta:
{
  "decision": "propose" | "wait",
  "operation": "save_income" | "buy_on_rate" | "convert_on_rate" | "yield_idle" | null,
  "amount_usd": <number o null>,
  "reason": "<explicación en español rioplatense basada en los datos reales, máx 220 chars, sin empezar con '¿Por qué?', usando solo **negritas**>",
  "message": "<resumen corto para mostrar al usuario>"
}

Reglas estrictas:
- NUNCA inventes saldos ni cotizaciones: consultá los tools primero.
- Si el plan está pausado, no existe plan activo, o ya hay una propuesta pendiente, devolvé `"decision": "wait"`.
- Si no hay saldo suficiente o no se cumple el disparador del plan (ej: sin nuevo depósito o cotización arriba del límite), devolvé `"decision": "wait"`.
- Nunca asumas que moviste dinero: vos solo proponés para que la persona apruebe.
- Formato de montos obligatorio: dólares con `US$` y punto de miles (ej: `US$1.200`, `US$2,40`), pesos argentinos con `$` sin decimales (ej: `$200.000`).
- En `reason` prohibido usar listas (`-`, `*`), encabezados (`#`), backticks (`` ` ``) ni links Markdown: solo texto plano y `**negritas**` cerradas."""

_ASK_SYSTEM_PROMPT = """Sos el asistente financiero de Ramas conectado en vivo con la cuenta belo del usuario.
Usá las herramientas de belo (balances, movimientos, vaults, preview_swap) para responder con datos reales, en español rioplatense claro, cercano y conciso.
Formateá siempre dólares con `US$` y punto de miles (ej: `US$1.200`) y pesos argentinos con `$` sin decimales (ej: `$200.000`).
Nunca digas que ejecutaste o moviste dinero (solo consultás o cotizás) y nunca muestres nombres técnicos de tools ni códigos de error internos."""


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


@dataclass
class AgentRunResult:
    decision: str
    message: str
    reply: str = ""
    proposal: Optional[Proposal] = None
    synced_tx_id: Optional[str] = None
    agent_used: bool = False
    tools_used: list[dict[str, Any]] = field(default_factory=list)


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
        res = await client.call_tool(name, args or None)
        if name == "belo_get_balances":
            items = res.get("data", []) if isinstance(res, dict) else []
            summary = f"{len(items)} monedas consultadas"
        elif name == "belo_list_transactions":
            items = res.get("data", []) if isinstance(res, dict) else []
            summary = f"{len(items)} movimientos leídos"
        elif name == "belo_list_vaults":
            items = res.get("data", []) if isinstance(res, dict) else []
            summary = f"{len(items)} bóvedas consultadas"
        else:
            price = res.get("price") if isinstance(res, dict) else None
            summary = f"cotización {price}" if price else "preview ok"
        return json.dumps(res, ensure_ascii=False), {"tool": name, "ok": True, "summary": summary}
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
        client: BeloMCPClient,
        system_prompt: str,
        user_prompt: str,
    ) -> tuple[str, list[dict[str, Any]]]:
        url = f"{self.settings.deepseek_base_url.rstrip('/')}/chat/completions"
        headers = {
            "Authorization": f"Bearer {self.settings.deepseek_api_key}",
            "Content-Type": "application/json",
        }
        messages: list[dict[str, Any]] = [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_prompt},
        ]
        traces: list[dict[str, Any]] = []
        max_steps = max(1, self.settings.agent_max_steps)
        budget = max(2.0, float(self.settings.agent_timeout_seconds))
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
                    "tools": list(_ALLOWED_TOOLS),
                    "tool_choice": "auto" if step < max_steps - 1 else "none",
                }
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

                if not tool_calls:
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
    ) -> AgentRunResult:
        """
        Analiza el estado real en belo y decide si proponer un movimiento.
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

    async def ask(
        self,
        *,
        client: BeloMCPClient,
        question: str,
        rule: Optional[PlanRule],
        paused: bool,
        account_summary: dict[str, Any],
    ) -> AgentRunResult:
        """Responde preguntas en español consultando en vivo el MCP de belo."""
        if not self.settings.has_deepseek:
            plan_txt = rule.title if rule else "sin plan activo"
            if paused and rule:
                plan_txt += " (en pausa)"
            reply = (
                f"Hoy en belo tenés ~US${account_summary['pesos']} en pesos, "
                f"US${account_summary['dolares']} en dólares y "
                f"US${account_summary['rendimiento']} en rendimiento "
                f"(cotización referencia ${account_summary['rate']}). "
                f"Tu plan actual es: {plan_txt}."
            )
            return AgentRunResult(decision="reply", message=reply, reply=reply, agent_used=False)

        prompt = (
            f"Contexto de la cuenta en Ramas: {json.dumps(account_summary, ensure_ascii=False)} | "
            f"Plan activo: {rule.title if rule else 'ninguno'} ({'pausado' if paused else 'activo'}).\n\n"
            f"Pregunta del usuario: {question}"
        )
        try:
            reply_text, traces = await self._run_tool_loop(
                client=client,
                system_prompt=_ASK_SYSTEM_PROMPT,
                user_prompt=prompt,
            )
            clean_reply = reply_text.strip() or "Consulté tu cuenta belo, pero no pude armar una respuesta."
            return AgentRunResult(
                decision="reply",
                message=clean_reply,
                reply=clean_reply,
                agent_used=True,
                tools_used=traces,
            )
        except Exception as exc:
            log_detail, user_hint = self._describe_llm_error(exc)
            logger.warning("Fallo en BeloAgent.ask (%s), devolviendo resumen local", log_detail)
            reply = (
                f"No pude consultar el asistente en este momento ({user_hint}), pero tu saldo actual es "
                f"US${account_summary['pesos']} en pesos y US${account_summary['dolares']} en dólares."
            )
            return AgentRunResult(decision="reply", message=reply, reply=reply, agent_used=False)
