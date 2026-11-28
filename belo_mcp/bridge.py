"""
Puente entre belo_mcp y el contrato de Ramas (docs/api.md).

Responsabilidades:
- Convertir balances y bóvedas reales de belo al objeto Account de Ramas
  (pesos, dolares, rendimiento expresados en equivalentes US$ + rate).
- Calcular Profile (ingreso promedio, frecuencia, gasto promedio) desde
  el historial real de belo_list_transactions.
- Ejecutar swaps aprobados de forma segura: re-cotiza con preview_swap,
  aborta si la cotización cambió > 1 %, confirma y pollea get_transaction
  hasta estado terminal ("success" / "failed").
"""

from __future__ import annotations

import asyncio
from dataclasses import dataclass
from datetime import datetime
from decimal import Decimal, ROUND_HALF_UP
from typing import Any, Optional

from .client import BeloToolError
from .tools import BeloTools, SwapQuote, Transaction

_USD_STABLECOINS = {"USDT", "USDC", "USD", "DAI"}
_ARS_CODES = {"ARGt", "ARS"}
_HUNDRED = Decimal("100")


def _to_float_money(amount: Decimal) -> float:
    """Convierte Decimal a float redondeado a 2 decimales solo para JSON de salida."""
    return float(amount.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP))


def _parse_iso(ts: Optional[str]) -> Optional[datetime]:
    if not ts:
        return None
    try:
        return datetime.fromisoformat(ts.replace("Z", "+00:00"))
    except ValueError:
        return None


def _estimate_cadence(dates: list[datetime]) -> str:
    """Estima la frecuencia legible de ingresos a partir de fechas ordenadas."""
    if len(dates) < 2:
        return "una vez por mes"
    ordered = sorted(dates)
    gaps = [
        (ordered[i] - ordered[i - 1]).total_seconds() / 86400
        for i in range(1, len(ordered))
    ]
    avg_days = sum(gaps) / len(gaps)
    if avg_days <= 9:
        return "todas las semanas"
    if avg_days <= 19:
        return "cada 15 días"
    return "una vez por mes"


@dataclass
class RamasAccount:
    """Modelo Account alineado a GET /api/account (docs/api.md §3.2 A)."""
    pesos: float
    dolares: float
    rendimiento: float
    rate: float
    mode: str = "belo"
    belotag: Optional[str] = None

    def to_dict(self) -> dict[str, Any]:
        return {
            "pesos": self.pesos,
            "dolares": self.dolares,
            "rendimiento": self.rendimiento,
            "rate": self.rate,
            "mode": self.mode,
            "belotag": self.belotag,
        }


@dataclass
class RamasProfile:
    """Modelo Profile alineado a GET /api/profile (docs/api.md §3.3)."""
    income: float
    income_every: str
    spend: float
    rate: float

    def to_dict(self) -> dict[str, Any]:
        return {
            "income": self.income,
            "income_every": self.income_every,
            "spend": self.spend,
            "rate": self.rate,
        }


@dataclass
class SwapExecutionResult:
    """Resultado de ejecutar una propuesta aprobada contra belo MCP."""
    status: str  # "executed" | "failed" | "cancelled_rate_changed" | "awaiting_approval"
    message: str
    quote: Optional[SwapQuote] = None
    transaction: Optional[Transaction] = None
    approval_url: Optional[str] = None
    approval_expires_at: Optional[str] = None

    def to_dict(self) -> dict[str, Any]:
        return {
            "status": self.status,
            "message": self.message,
            "transaction_id": self.transaction.id if self.transaction else (
                self.quote.id if self.quote else None
            ),
            "approval_url": self.approval_url,
            "approval_expires_at": self.approval_expires_at,
        }


class BeloRamasBridge:
    """Adaptador de alto nivel entre BeloTools y los contratos de Ramas."""

    def __init__(
        self,
        tools: BeloTools,
        default_rate: str | Decimal = Decimal("1280"),
        rate_tolerance_pct: str | Decimal = Decimal("1.0"),
    ):
        self.tools = tools
        self.default_rate = Decimal(str(default_rate))
        self.rate_tolerance_pct = Decimal(str(rate_tolerance_pct))

    async def get_live_rate(self) -> Decimal:
        """
        Intenta leer la cotización actual USDT/ARGt vía preview_swap.
        Si la cuenta no tiene saldo suficiente para cotizar, devuelve default_rate.
        """
        try:
            quote = await self.tools.preview_swap(
                pair_code="USDT/ARGt",
                quote_amount="1.00",
                quote_currency="USDT",
                swap_type="BUY",
            )
            if quote.price:
                price = Decimal(quote.price)
                if price > 0:
                    return price
        except (BeloToolError, RuntimeError, ValueError, KeyError, AttributeError, TypeError, ArithmeticError):
            pass
        return self.default_rate

    async def get_account(
        self,
        belotag: Optional[str] = None,
        rate_override: Optional[str | Decimal] = None,
    ) -> RamasAccount:
        """
        Lee saldos y bóvedas desde belo MCP y devuelve el Account de Ramas
        con pesos, dolares y rendimiento expresados en equivalentes US$.
        """
        balances = await self.tools.get_balances()
        vaults = await self.tools.list_vaults()
        rate = (
            Decimal(str(rate_override))
            if rate_override is not None
            else await self.get_live_rate()
        )

        pesos_ars = Decimal("0")
        dolares_usd = Decimal("0")
        rendimiento_usd = Decimal("0")

        for b in balances:
            available = Decimal(b.available)
            if b.currency in _ARS_CODES:
                pesos_ars += available
            elif b.currency in _USD_STABLECOINS:
                dolares_usd += available

        for v in vaults:
            bal = Decimal(v.balance)
            if v.currency_code in _ARS_CODES:
                rendimiento_usd += bal / rate if rate > 0 else Decimal("0")
            elif v.currency_code in _USD_STABLECOINS:
                rendimiento_usd += bal

        pesos_usd = pesos_ars / rate if rate > 0 else Decimal("0")

        return RamasAccount(
            pesos=_to_float_money(pesos_usd),
            dolares=_to_float_money(dolares_usd),
            rendimiento=_to_float_money(rendimiento_usd),
            rate=float(rate.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)),
            mode="belo",
            belotag=belotag,
        )

    async def get_profile(
        self,
        limit: int = 50,
        rate_override: Optional[str | Decimal] = None,
    ) -> RamasProfile:
        """
        Estima ingreso promedio, frecuencia y gasto promedio desde transacciones reales.
        Si la cuenta no tiene historial, devuelve ceros sin fallar.
        """
        txs = await self.tools.list_transactions(limit=limit)
        rate = (
            Decimal(str(rate_override))
            if rate_override is not None
            else await self.get_live_rate()
        )

        incomes_usd: list[Decimal] = []
        income_dates: list[datetime] = []
        spends_usd: list[Decimal] = []

        for tx in txs:
            if tx.status != "success" or not tx.amount or not tx.currency:
                continue

            raw_amt = abs(Decimal(tx.amount))
            if tx.currency in _ARS_CODES:
                usd_amt = raw_amt / rate if rate > 0 else Decimal("0")
            elif tx.currency in _USD_STABLECOINS:
                usd_amt = raw_amt
            else:
                continue

            if tx.type == "deposit":
                incomes_usd.append(usd_amt)
                dt = _parse_iso(tx.created_at)
                if dt:
                    income_dates.append(dt)
            elif tx.type in {"withdrawal", "transfer", "pix_payout"}:
                spends_usd.append(usd_amt)

        avg_income = (
            sum(incomes_usd, Decimal("0")) / Decimal(len(incomes_usd))
            if incomes_usd
            else Decimal("0")
        )
        avg_spend = (
            sum(spends_usd, Decimal("0")) / Decimal(len(spends_usd))
            if spends_usd
            else Decimal("0")
        )

        return RamasProfile(
            income=_to_float_money(avg_income),
            income_every=_estimate_cadence(income_dates) if incomes_usd else "sin movimientos",
            spend=_to_float_money(avg_spend),
            rate=float(rate.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)),
        )

    async def execute_approved_swap(
        self,
        pair_code: str,
        quote_amount: str,
        quote_currency: str,
        swap_type: str,
        expected_rate: str | Decimal,
        poll_interval: float = 1.0,
        max_polls: int = 15,
    ) -> SwapExecutionResult:
        """
        Ejecuta un swap aprobado siguiendo las reglas de seguridad de belo y Ramas:
        1. Re-cotiza con preview_swap (todavía no mueve fondos).
        2. Si el precio cambió > rate_tolerance_pct (default 1 %), aborta sin confirmar.
        3. Confirma (confirm_swap) y pollea get_transaction hasta estado terminal.
        """
        quote = await self.tools.preview_swap(
            pair_code=pair_code,
            quote_amount=quote_amount,
            quote_currency=quote_currency,
            swap_type=swap_type,
        )

        expected = Decimal(str(expected_rate))
        if quote.price and expected > 0:
            actual = Decimal(quote.price)
            drift_pct = (abs(actual - expected) / expected) * _HUNDRED
            if drift_pct > self.rate_tolerance_pct:
                return SwapExecutionResult(
                    status="cancelled_rate_changed",
                    message="El precio del dólar cambió más de 1 %. Te preparé una propuesta nueva.",
                    quote=quote,
                )

        conf = await self.tools.confirm_swap(quote.id, wait_for_approval=False)
        last_status = conf.status
        tx: Optional[Transaction] = None

        if last_status not in {"success", "failed"}:
            for _ in range(max_polls):
                await asyncio.sleep(poll_interval)
                tx = await self.tools.get_transaction(conf.id)
                last_status = tx.status
                if last_status in {"success", "failed"}:
                    break

        if last_status == "success":
            return SwapExecutionResult(
                status="executed",
                message="Listo: operación ejecutada en belo.",
                quote=quote,
                transaction=tx,
            )

        if last_status == "failed":
            return SwapExecutionResult(
                status="failed",
                message="La operación no se completó en belo. No se movió plata.",
                quote=quote,
                transaction=tx,
            )

        return SwapExecutionResult(
            status="awaiting_approval",
            message="Tu operación espera aprobación en la app de belo.",
            quote=quote,
            transaction=tx,
            approval_url=conf.approval_url,
            approval_expires_at=conf.approval_expires_at,
        )
