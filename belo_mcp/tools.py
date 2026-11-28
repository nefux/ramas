"""
BeloTools — Wrapper tipado de los 7 tools core de belo.

Convierte las respuestas crudas del MCP en dataclasses de Python
con tipos claros. Montos siempre como strings, nunca floats.
"""

from dataclasses import dataclass, field
from typing import Any, Optional

from .client import BeloMCPClient


# ─── Dataclasses de respuesta ────────────────────────────────────

@dataclass
class Balance:
    """Saldo de una moneda en la cuenta belo."""
    currency: str                       # "USDT", "ARGt", "BTC", etc. (currencyCode)
    available: str                      # "1500.00" — siempre string
    name: str = ""                      # "Tether USD", "Argentine Peso Token"
    currency_type: str = ""             # "crypto", "stablecoin", "fiat_token"
    decimals: int = 2
    yield_rate: Optional[str] = None    # Tasa anual, ej: "3.32%"
    extra_yield: Optional[str] = None   # Boost activo, ej: "6.67%"
    total_yield: Optional[str] = None   # Tasa total con boost, ej: "10.00%"
    earned_total: str = "0"             # Ganancia lifetime
    earned_today: str = "0"             # Ganancia hoy
    earned_month: str = "0"             # Ganancia este mes


@dataclass
class Transaction:
    """Una transacción en belo."""
    id: str
    status: str                         # "awaiting_approval", "pending", "success", "failed"
    type: Optional[str] = None
    amount: Optional[str] = None
    currency: Optional[str] = None
    created_at: Optional[str] = None
    updated_at: Optional[str] = None
    description: Optional[str] = None
    metadata: Optional[dict] = None
    receipt: Optional[dict] = None
    approval: Optional[dict] = None


@dataclass
class SwapQuote:
    """Cotización de un swap (resultado de preview)."""
    id: str                             # Transaction ID para confirmar
    status: str = ""
    pair_code: str = ""
    swap_type: str = ""                 # "BUY" o "SELL"
    price: Optional[str] = None
    base_amount: Optional[str] = None
    base_currency: Optional[str] = None
    quote_amount: Optional[str] = None
    quote_currency: Optional[str] = None
    expires_at: Optional[str] = None
    debits: list = field(default_factory=list)


@dataclass
class SwapConfirmation:
    """Resultado de confirmar un swap."""
    id: str
    status: str                         # "awaiting_approval", "pending", "success", "failed"
    approval_expires_at: Optional[str] = None
    approval_url: Optional[str] = None


@dataclass
class Vault:
    """Bóveda de ahorro en belo."""
    id: str
    name: str
    balance: str                        # Siempre string
    currency_code: str
    description: Optional[str] = None
    goal_amount: Optional[str] = None
    is_yield_active: bool = False
    rate: Optional[str] = None          # Tasa anual, ej: "35.00%"
    earned: Optional[dict] = None       # {total, today, yesterday, week, month, year}


# ─── Helpers de parseo ───────────────────────────────────────────

def _parse_transaction(tx: dict[str, Any]) -> Transaction:
    """Convierte un dict de transacción de belo MCP en Transaction."""
    return Transaction(
        id=tx["id"],
        status=tx.get("status", ""),
        type=tx.get("type"),
        amount=tx.get("amount"),
        currency=tx.get("currency"),
        created_at=tx.get("createdAt"),
        updated_at=tx.get("updatedAt"),
        description=tx.get("description"),
        metadata=tx.get("metadata"),
        receipt=tx.get("receipt"),
        approval=tx.get("approval"),
    )


def _parse_vault(v: dict[str, Any]) -> Vault:
    """Convierte un dict de vault de belo MCP en Vault."""
    details = v.get("details") or {}
    return Vault(
        id=str(v["id"]),
        name=details.get("name", ""),
        balance=v.get("balance", "0"),
        currency_code=v.get("currencyCode", ""),
        description=details.get("description"),
        goal_amount=details.get("goalAmount"),
        is_yield_active=v.get("isYieldActive", False),
        rate=v.get("rate"),
        earned=v.get("earned"),
    )


# ─── BeloTools ───────────────────────────────────────────────────

class BeloTools:
    """
    Wrapper tipado sobre los 7 tools core de belo MCP.

    Uso:
        client = BeloMCPClient()
        await client.connect()
        tools = BeloTools(client)
        balances = await tools.get_balances()
    """

    def __init__(self, client: BeloMCPClient):
        self.client = client

    # ── 1. Balances ──────────────────────────────────────────

    async def get_balances(self) -> list[Balance]:
        """
        Obtiene los saldos disponibles por moneda.
        Llamar antes de cualquier swap para saber qué hay disponible.
        """
        raw = await self.client.call_tool("belo_get_balances")
        data = raw if isinstance(raw, list) else raw.get("data", [])

        balances = []
        for item in data:
            earned = item.get("earned") or {}
            yield_info = item.get("yield") or {}

            balances.append(Balance(
                currency=item.get("currencyCode") or item.get("currency", ""),
                available=item["available"],
                name=item.get("name", ""),
                currency_type=item.get("type", ""),
                decimals=item.get("decimals", 2),
                yield_rate=yield_info.get("rate"),
                extra_yield=yield_info.get("extraYield"),
                total_yield=yield_info.get("totalYield"),
                earned_total=earned.get("total", "0"),
                earned_today=earned.get("today", "0"),
                earned_month=earned.get("month", "0"),
            ))

        return balances

    # ── 2. Transacciones ─────────────────────────────────────

    async def list_transactions(
        self,
        page: int = 1,
        limit: int = 20,
        type: Optional[str] = None,
        from_date: Optional[str] = None,
        to_date: Optional[str] = None,
        currency: Optional[str] = None,
    ) -> list[Transaction]:
        """
        Lista el historial de transacciones, paginado.

        Args:
            page: Número de página (desde 1)
            limit: Resultados por página (1-100)
            type: Filtrar por tipo ("deposit", "withdrawal", "swap", "transfer", "pix_payout")
            from_date: Desde (ISO-8601)
            to_date: Hasta (ISO-8601)
            currency: Filtrar por moneda (ej: "USDT")
        """
        args: dict[str, Any] = {"page": page, "limit": limit}
        if type:
            args["type"] = type
        if from_date:
            args["from"] = from_date
        if to_date:
            args["to"] = to_date
        if currency:
            args["currency"] = currency

        raw = await self.client.call_tool("belo_list_transactions", args)
        data = raw if isinstance(raw, list) else raw.get("data", [])
        return [_parse_transaction(tx) for tx in data]

    # ── 3. Preview Swap ──────────────────────────────────────

    async def preview_swap(
        self,
        pair_code: str,
        quote_amount: str,
        quote_currency: str,
        swap_type: str,
    ) -> SwapQuote:
        """
        Cotiza una conversión. NO mueve fondos — es seguro.

        Args:
            pair_code: Par de trading, ej: "USDT/ARGt"
            quote_amount: Monto como STRING, ej: "100.00"
            quote_currency: Moneda del monto, ej: "USDT"
            swap_type: "BUY" o "SELL" relativo a la base del par

        Returns:
            SwapQuote con el id para confirmar y los detalles de la cotización
        """
        raw = await self.client.call_tool("belo_preview_swap", {
            "pairCode": pair_code,
            "quoteAmount": quote_amount,
            "quoteCurrency": quote_currency,
            "type": swap_type,
        })

        returned_pair = raw.get("pairCode", pair_code)
        pair_parts = returned_pair.split("/", 1) if "/" in returned_pair else []
        inferred_base = pair_parts[0] if len(pair_parts) == 2 else None

        return SwapQuote(
            id=raw["id"],
            status=raw.get("status", ""),
            pair_code=returned_pair,
            swap_type=raw.get("type", swap_type),
            price=raw.get("price"),
            base_amount=raw.get("baseAmount"),
            base_currency=raw.get("baseCurrency") or inferred_base,
            quote_amount=raw.get("quoteAmount"),
            quote_currency=raw.get("quoteCurrency") or quote_currency,
            expires_at=raw.get("expiresAt"),
            debits=raw.get("debits", []),
        )

    # ── 4. Confirm Swap ──────────────────────────────────────

    async def confirm_swap(
        self,
        transaction_id: str,
        wait_for_approval: bool = False,
    ) -> SwapConfirmation:
        """
        Confirma un swap previamente cotizado.
        MUEVE FONDOS REALES. IRREVERSIBLE.

        Args:
            transaction_id: El id del SwapQuote obtenido de preview_swap()
            wait_for_approval: Si True, espera a que el usuario apruebe en belo app

        Returns:
            SwapConfirmation con status y expiración de aprobación
        """
        args: dict[str, Any] = {"transactionId": transaction_id}
        if wait_for_approval:
            args["waitForApproval"] = True

        raw = await self.client.call_tool("belo_confirm_swap", args)

        return SwapConfirmation(
            id=raw.get("id", transaction_id),
            status=raw.get("status", ""),
            approval_expires_at=raw.get("approvalExpiresAt"),
            approval_url=raw.get("approvalUrl"),
        )

    # ── 5. Get Transaction ───────────────────────────────────

    async def get_transaction(self, transaction_id: str) -> Transaction:
        """
        Obtiene el estado actual de una transacción.
        Usar para pollear después de confirm_swap() hasta estado terminal ("success"/"failed").
        """
        raw = await self.client.call_tool("belo_get_transaction", {
            "transactionId": transaction_id,
        })
        return _parse_transaction(raw)

    # ── 6. List Vaults ───────────────────────────────────────

    async def list_vaults(
        self, currency_code: Optional[str] = None
    ) -> list[Vault]:
        """
        Lista las bóvedas de ahorro.
        Nota: Las bóvedas son READ-ONLY vía MCP — no se puede mover fondos.
        """
        args = {}
        if currency_code:
            args["currencyCode"] = currency_code

        raw = await self.client.call_tool("belo_list_vaults", args)
        data = raw if isinstance(raw, list) else raw.get("data", [])
        return [_parse_vault(v) for v in data]

    # ── 7. Get Vault ─────────────────────────────────────────

    async def get_vault(self, vault_id: str) -> Vault:
        """
        Obtiene el detalle de una bóveda específica con ganancias acumuladas.

        El campo `earned` tiene: total, today, yesterday, week, month, year
        (todos como strings decimales).
        """
        raw = await self.client.call_tool("belo_get_vault", {
            "vaultId": vault_id,
        })
        return _parse_vault(raw)
