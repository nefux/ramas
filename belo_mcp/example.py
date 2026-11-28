"""
Ejemplo de uso del módulo belo_mcp.

Ejecutar: python -m belo_mcp.example

Solo operaciones de lectura + un preview (sin confirmar).
No mueve fondos.
"""

import asyncio
from decimal import Decimal

from .client import BeloMCPClient, BeloToolError
from .tools import BeloTools


async def main():
    print("=" * 50)
    print("  belo MCP — Test de conexión")
    print("=" * 50)
    print()

    async with BeloMCPClient() as client:
        tools = BeloTools(client)

        # ── 1. Balances ──────────────────────────────────
        print("📊 Saldos:")
        print("-" * 40)
        balances = await tools.get_balances()
        for b in balances:
            line = f"  {b.currency:<5} ({b.name}): {b.available}"
            if b.total_yield:
                line += f"  (rinde {b.yield_rate}, total con boost {b.total_yield})"
            elif b.yield_rate:
                line += f"  (rinde {b.yield_rate} anual)"
            if Decimal(b.earned_today) > 0:
                line += f"  — ganaste hoy: {b.earned_today}"
            print(line)
        print()

        # ── 2. Últimas transacciones ─────────────────────
        print("📜 Últimas 5 transacciones:")
        print("-" * 40)
        txs = await tools.list_transactions(limit=5)
        if not txs:
            print("  (ninguna)")
        for tx in txs:
            print(f"  [{tx.status}] {tx.type or '?'}: {tx.amount or '?'} {tx.currency or ''}")
            if tx.created_at:
                print(f"           {tx.created_at}")
        print()

        # ── 3. Vaults ────────────────────────────────────
        print("🏦 Bóvedas de ahorro:")
        print("-" * 40)
        vaults = await tools.list_vaults()
        if not vaults:
            print("  (ninguna)")
        for v in vaults:
            line = f"  {v.name}: {v.balance} {v.currency_code}"
            if v.goal_amount:
                line += f"  (meta: {v.goal_amount})"
            if v.is_yield_active and v.rate:
                line += f"  🌱 rindiendo {v.rate}"
            print(line)
        print()

        # ── 4. Preview de swap (sin confirmar) ───────────
        print("💱 Preview de swap (USDT/ARGt — solo cotización):")
        print("-" * 40)
        try:
            quote = await tools.preview_swap(
                pair_code="USDT/ARGt",
                quote_amount="1.00",
                quote_currency="USDT",
                swap_type="BUY",
            )
            print(f"  ID:      {quote.id}")
            print(f"  Precio:  {quote.price}")
            print(f"  Recibís: {quote.base_amount} {quote.base_currency or ''}")
            print(f"  Pagás:   {quote.quote_amount} {quote.quote_currency or ''}")
            print(f"  Expira:  {quote.expires_at}")
            print("  ⚠️  NO se ejecutó — es solo una cotización")
        except BeloToolError as e:
            first_line = str(e).splitlines()[0]
            print(f"  ⚠️  Cotización rechazada por belo (no se movieron fondos): {first_line}")
        except Exception as e:
            print(f"  ⚠️  No se pudo cotizar: {e}")
        print()

        print("✅ Test completo — no se movieron fondos")


if __name__ == "__main__":
    asyncio.run(main())
