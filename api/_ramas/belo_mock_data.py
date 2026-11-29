"""
Datos simulados maduros de Belo MCP y cliente ``SimulatedBeloMCPClient`` para Ramas.

Provee un snapshot coherente (~6 meses de actividad fintech argentina/LATAM para
``@sofi.belo``) respetando exactamente los esquemas, nombres de campos y tipos de
strings decimales consumidos por ``belo_mcp.tools.BeloTools`` y
``belo_mcp.bridge.BeloRamasBridge``.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP
from typing import Any, Optional

from belo_mcp.client import BeloToolError

SIMULATED_BELOTAG: str = "@sofi.belo"
SIMULATED_RATE_ARS_PER_USD: float = 1280.0

_USD_STABLECOINS = {"USDT", "USDC", "DAI", "USD"}
_ARS_CODES = {"ARGt", "ARS"}

_CURRENCY_DECIMALS: dict[str, int] = {
    "ARGt": 2,
    "ARS": 2,
    "USDT": 6,
    "USDC": 6,
    "DAI": 6,
    "BTC": 8,
    "ETH": 8,
}

# Precios de referencia en USD para calcular cruces y equivalentes consistentes.
_USD_PRICES: dict[str, Decimal] = {
    "USDT": Decimal("1.000000"),
    "USDC": Decimal("0.998833"),  # ~1278.50 ARGt
    "DAI": Decimal("0.999222"),   # ~1279.00 ARGt
    "ARGt": Decimal("1") / Decimal(str(SIMULATED_RATE_ARS_PER_USD)),
    "ARS": Decimal("1") / Decimal(str(SIMULATED_RATE_ARS_PER_USD)),
    "BTC": Decimal("96400.00"),
    "ETH": Decimal("3420.00"),
}

_EXPLICIT_PAIR_PRICES: dict[str, Decimal] = {
    "USDT/ARGt": Decimal("1280.00"),
    "USDT/ARS": Decimal("1280.00"),
    "USDC/ARGt": Decimal("1278.50"),
    "USDC/ARS": Decimal("1278.50"),
    "DAI/ARGt": Decimal("1279.00"),
    "DAI/ARS": Decimal("1279.00"),
    "ARGt/USDT": (Decimal("1") / Decimal("1280.00")).quantize(
        Decimal("0.00000001"), rounding=ROUND_HALF_UP
    ),
    "ARS/USDT": (Decimal("1") / Decimal("1280.00")).quantize(
        Decimal("0.00000001"), rounding=ROUND_HALF_UP
    ),
    "BTC/USDT": Decimal("96400.00"),
    "BTC/USDC": Decimal("96512.00"),
    "ETH/USDT": Decimal("3420.00"),
    "ETH/USDC": Decimal("3424.00"),
    "BTC/ARGt": Decimal("123392000.00"),
    "ETH/ARGt": Decimal("4377600.00"),
}

_CANONICAL_CURRENCIES: dict[str, str] = {
    "argt": "ARGt",
    "ars": "ARGt",
    "usdt": "USDT",
    "usdc": "USDC",
    "dai": "DAI",
    "btc": "BTC",
    "eth": "ETH",
}


def _resolve_now(now: datetime | None) -> datetime:
    if now is None:
        return datetime.now(timezone.utc)
    if now.tzinfo is None:
        return now.replace(tzinfo=timezone.utc)
    return now.astimezone(timezone.utc)


def _iso_utc(dt: datetime) -> str:
    return dt.astimezone(timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def _fmt_decimal(value: Decimal, decimals: int) -> str:
    quant = Decimal("1") if decimals == 0 else Decimal(f"1e-{decimals}")
    return str(value.quantize(quant, rounding=ROUND_HALF_UP))


def _canonical_currency(code: str) -> str:
    cleaned = code.strip()
    return _CANONICAL_CURRENCIES.get(cleaned.lower(), cleaned.upper())


def _to_usd_equivalent(amount: Decimal, currency: str, rate: Decimal) -> Decimal:
    ccy = _canonical_currency(currency)
    if ccy in _ARS_CODES:
        return amount / rate if rate > 0 else Decimal("0")
    if ccy in _USD_STABLECOINS:
        return amount
    price = _USD_PRICES.get(ccy, Decimal("0"))
    return amount * price


def get_mock_balances(
    currency_code: str | None = None,
    now: datetime | None = None,
) -> dict[str, Any]:
    """
    Devuelve saldos simulados de belo en el formato exacto de ``belo_get_balances``.

    Incluye 6 monedas (``ARGt``, ``USDT``, ``USDC``, ``DAI``, ``BTC``, ``ETH``) con
    montos como strings decimales, tasas ``yield`` y ganancias ``earned``.
    """
    _resolve_now(now)
    balances: list[dict[str, Any]] = [
        {
            "currencyCode": "ARGt",
            "name": "Argentine Peso Token",
            "type": "fiat_token",
            "decimals": 2,
            "available": "1008640.00",
            "yield": {
                "rate": "34.50%",
                "extraYield": "0.00%",
                "totalYield": "34.50%",
            },
            "earned": {
                "total": "142380.50",
                "today": "957.12",
                "yesterday": "954.80",
                "week": "6691.40",
                "month": "28450.00",
                "year": "142380.50",
            },
        },
        {
            "currencyCode": "USDT",
            "name": "Tether USD",
            "type": "stablecoin",
            "decimals": 6,
            "available": "575.000000",
            "yield": {
                "rate": "3.32%",
                "extraYield": "6.68%",
                "totalYield": "10.00%",
            },
            "earned": {
                "total": "41.850000",
                "today": "0.238740",
                "yesterday": "0.238100",
                "week": "1.668200",
                "month": "7.250000",
                "year": "41.850000",
            },
        },
        {
            "currencyCode": "USDC",
            "name": "USD Coin",
            "type": "stablecoin",
            "decimals": 6,
            "available": "226.000000",
            "yield": {
                "rate": "3.15%",
                "extraYield": "4.85%",
                "totalYield": "8.00%",
            },
            "earned": {
                "total": "19.420000",
                "today": "0.113973",
                "yesterday": "0.113650",
                "week": "0.796800",
                "month": "3.450000",
                "year": "19.420000",
            },
        },
        {
            "currencyCode": "DAI",
            "name": "Dai",
            "type": "stablecoin",
            "decimals": 6,
            "available": "70.000000",
            "yield": {
                "rate": "3.00%",
                "extraYield": "4.00%",
                "totalYield": "7.00%",
            },
            "earned": {
                "total": "6.120000",
                "today": "0.035575",
                "yesterday": "0.035490",
                "week": "0.248900",
                "month": "1.080000",
                "year": "6.120000",
            },
        },
        {
            "currencyCode": "BTC",
            "name": "Bitcoin",
            "type": "crypto",
            "decimals": 8,
            "available": "0.00051500",
            "yield": {
                "rate": "0.50%",
                "extraYield": "0.00%",
                "totalYield": "0.50%",
            },
            "earned": {
                "total": "0.00002100",
                "today": "0.00000012",
                "yesterday": "0.00000012",
                "week": "0.00000082",
                "month": "0.00000350",
                "year": "0.00002100",
            },
        },
        {
            "currencyCode": "ETH",
            "name": "Ethereum",
            "type": "crypto",
            "decimals": 8,
            "available": "0.00610000",
            "yield": {
                "rate": "2.20%",
                "extraYield": "0.00%",
                "totalYield": "2.20%",
            },
            "earned": {
                "total": "0.00158000",
                "today": "0.00000874",
                "yesterday": "0.00000872",
                "week": "0.00006110",
                "month": "0.00026500",
                "year": "0.00158000",
            },
        },
    ]

    if currency_code:
        target = currency_code.strip().lower()
        balances = [b for b in balances if b["currencyCode"].lower() == target]

    return {"data": balances}


@dataclass(frozen=True)
class _TxBlueprint:
    tx_id: str
    days_ago: float
    tx_type: str
    status: str
    amount: str
    currency: str
    description: str
    metadata: dict[str, Any]
    receipt: dict[str, Any]
    settle_seconds: int = 8


# 40 movimientos ordenados cronológicamente (más reciente primero) en los últimos 180 días.
# Los tipos ("deposit", "withdrawal", "transfer", "pix_payout", "swap", "yield", "reward") y
# estados ("success", "pending") son 100 % compatibles con BeloTools y BeloRamasBridge.
_TX_BLUEPRINTS: tuple[_TxBlueprint, ...] = (
    _TxBlueprint(
        "tx-belo-001", 0.15, "withdrawal", "pending", "42850.00", "ARGt",
        "Pago con tarjeta Belo en Farmacity Palermo",
        {"category": "farmacia", "channel": "belo_card", "merchant": "Farmacity", "cashbackPct": "2.0"},
        {"cardLast4": "4821", "authCode": "BEL90412", "statusDetail": "pendiente de liquidación"},
        settle_seconds=0,
    ),
    _TxBlueprint(
        "tx-belo-002", 0.65, "transfer", "pending", "120000.00", "ARGt",
        "Transferencia CVU saliente a alias juan.mp.ars",
        {"category": "transferencia", "channel": "cvu", "targetAlias": "juan.mp.ars"},
        {"cvuOrigin": "0000007900273451982011", "cbuTarget": "0000003100084512903412", "coelsaId": "COELSA-998120"},
        settle_seconds=0,
    ),
    _TxBlueprint(
        "tx-belo-003", 1.8, "reward", "success", "0.00001850", "BTC",
        "Cashback Belo 2% por compra en Mercado Libre",
        {"category": "cashback", "channel": "belo_card", "cashbackPct": "2.0", "relatedTx": "tx-belo-004"},
        {"rewardType": "card_cashback", "creditedCurrency": "BTC"},
        settle_seconds=2,
    ),
    _TxBlueprint(
        "tx-belo-004", 1.9, "withdrawal", "success", "194900.00", "ARGt",
        "Compra en Mercado Libre con tarjeta Mastercard Belo",
        {"category": "compras", "channel": "belo_card", "merchant": "Mercado Libre"},
        {"cardLast4": "4821", "commerce": "MERCADOLIBRE*AR", "installments": 1},
        settle_seconds=4,
    ),
    _TxBlueprint(
        "tx-belo-005", 3.5, "swap", "success", "250.000000", "USDT",
        "Conversión ARGt a USDT para dolarizar excedente",
        {"category": "swap", "pairCode": "USDT/ARGt", "rate": "1280.00", "direction": "BUY", "fromCurrency": "ARGt", "fromAmount": "320000.00"},
        {"debits": [{"currency": "ARGt", "amount": "321250.00"}], "credits": [{"currency": "USDT", "amount": "250.000000"}]},
        settle_seconds=5,
    ),
    _TxBlueprint(
        "tx-belo-006", 5.2, "deposit", "success", "1620.000000", "USDT",
        "Cobro honorarios UX Product Design vía Deel",
        {"category": "ingreso", "channel": "crypto_transfer", "network": "Arbitrum", "sender": "Deel Payroll"},
        {"network": "Arbitrum One", "txHash": "0x8a4f21e9b701c312d4a509f11288a1c3b7d9e004"},
        settle_seconds=18,
    ),
    _TxBlueprint(
        "tx-belo-007", 7.4, "withdrawal", "success", "86320.00", "ARGt",
        "Pago QR en Supermercado Coto Colegiales",
        {"category": "supermercado", "channel": "qr_interoperable", "merchant": "Coto CICSA"},
        {"qrNetwork": "Transferencias 3.0", "commerce": "COTO SUC 118"},
        settle_seconds=3,
    ),
    _TxBlueprint(
        "tx-belo-008", 10.0, "yield", "success", "7.250000", "USDT",
        "Acreditación mensual de rendimientos USDT (10.00% TNA)",
        {"category": "rendimiento", "apy": "10.00%", "period": "mensual"},
        {"yieldSource": "belo_earn", "currency": "USDT"},
        settle_seconds=1,
    ),
    _TxBlueprint(
        "tx-belo-009", 10.1, "yield", "success", "28450.00", "ARGt",
        "Acreditación mensual de rendimientos ARGt (34.50% TNA)",
        {"category": "rendimiento", "apy": "34.50%", "period": "mensual"},
        {"yieldSource": "belo_earn", "currency": "ARGt"},
        settle_seconds=1,
    ),
    _TxBlueprint(
        "tx-belo-010", 13.5, "transfer", "success", "515000.00", "ARGt",
        "Transferencia alquiler y expensas a alias inmobiliaria.ba",
        {"category": "vivienda", "channel": "cvu", "targetAlias": "inmobiliaria.ba"},
        {"coelsaId": "COELSA-971204", "reference": "Alquiler Noviembre"},
        settle_seconds=9,
    ),
    _TxBlueprint(
        "tx-belo-011", 16.0, "withdrawal", "success", "41800.00", "ARGt",
        "Pago servicio Internet Personal Flow Fibertel",
        {"category": "servicios", "channel": "pago_servicios", "merchant": "Personal Flow"},
        {"serviceCode": "FLOW-FIB-4410", "invoice": "FC-0041-88921"},
        settle_seconds=6,
    ),
    _TxBlueprint(
        "tx-belo-012", 18.2, "withdrawal", "success", "20.000000", "USDC",
        "Suscripción mensual ChatGPT Plus (OpenAI)",
        {"category": "suscripciones", "channel": "belo_card", "merchant": "OpenAI"},
        {"cardLast4": "4821", "commerce": "OPENAI *CHATGPT"},
        settle_seconds=4,
    ),
    _TxBlueprint(
        "tx-belo-013", 22.0, "swap", "success", "256000.00", "ARGt",
        "Venta de 200 USDT a ARGt para gastos corrientes del mes",
        {"category": "swap", "pairCode": "USDT/ARGt", "rate": "1280.00", "direction": "SELL", "fromCurrency": "USDT", "fromAmount": "200.000000"},
        {"debits": [{"currency": "USDT", "amount": "200.000000"}], "credits": [{"currency": "ARGt", "amount": "256000.00"}]},
        settle_seconds=5,
    ),
    _TxBlueprint(
        "tx-belo-014", 25.4, "deposit", "success", "1550.000000", "USDC",
        "Cobro sueldo contractor LATAM vía Gusto",
        {"category": "ingreso", "channel": "crypto_transfer", "network": "Base", "sender": "Gusto Global"},
        {"network": "Base", "txHash": "0x2b9c74d1e5a108f2390b12a7c84d5e910f3c2201"},
        settle_seconds=14,
    ),
    _TxBlueprint(
        "tx-belo-015", 29.0, "withdrawal", "success", "34200.00", "ARGt",
        "Pago factura de luz Edenor",
        {"category": "servicios", "channel": "pago_servicios", "merchant": "Edenor"},
        {"serviceCode": "EDENOR-882190", "invoice": "ED-2026-10-991"},
        settle_seconds=5,
    ),
    _TxBlueprint(
        "tx-belo-016", 33.5, "withdrawal", "success", "118450.00", "ARGt",
        "Compra semanal en Supermercado Jumbo Palermo",
        {"category": "supermercado", "channel": "belo_card", "merchant": "Jumbo"},
        {"cardLast4": "4821", "commerce": "JUMBO PALERMO"},
        settle_seconds=3,
    ),
    _TxBlueprint(
        "tx-belo-017", 38.0, "deposit", "success", "420000.00", "ARGt",
        "Transferencia CVU entrante por consultoría diseño local",
        {"category": "ingreso", "channel": "cvu", "senderAlias": "estudio.norte.ars"},
        {"cvuTarget": "0000007900273451982011", "coelsaId": "COELSA-944018"},
        settle_seconds=7,
    ),
    _TxBlueprint(
        "tx-belo-018", 41.2, "swap", "success", "300.000000", "USDC",
        "Conversión ARGt a USDC para reserva impositiva",
        {"category": "swap", "pairCode": "USDC/ARGt", "rate": "1272.00", "direction": "BUY", "fromCurrency": "ARGt", "fromAmount": "381600.00"},
        {"debits": [{"currency": "ARGt", "amount": "381600.00"}], "credits": [{"currency": "USDC", "amount": "300.000000"}]},
        settle_seconds=5,
    ),
    _TxBlueprint(
        "tx-belo-019", 45.6, "pix_payout", "success", "142.000000", "USDT",
        "Pago PIX en Pousada Praia Mole, Florianópolis",
        {"category": "viajes", "channel": "pix", "country": "BR", "brlAmount": "825.40"},
        {"pixKey": "financeiro@praiamole.com.br", "e2eId": "E18236120202610141530s8821"},
        settle_seconds=11,
    ),
    _TxBlueprint(
        "tx-belo-020", 47.1, "pix_payout", "success", "68.500000", "USDT",
        "Pago PIX café y almuerzo en Mercado Público Florianópolis",
        {"category": "viajes", "channel": "pix", "country": "BR", "brlAmount": "398.10"},
        {"pixKey": "04.882.190/0001-32", "e2eId": "E18236120202610121310a1190"},
        settle_seconds=9,
    ),
    _TxBlueprint(
        "tx-belo-021", 52.0, "deposit", "success", "1580.000000", "USDT",
        "Cobro honorarios UX Product Design vía Deel",
        {"category": "ingreso", "channel": "crypto_transfer", "network": "Arbitrum", "sender": "Deel Payroll"},
        {"network": "Arbitrum One", "txHash": "0x7c10e8a4b211f098a3c456d1092e4b7a8c112203"},
        settle_seconds=16,
    ),
    _TxBlueprint(
        "tx-belo-022", 55.3, "transfer", "success", "490000.00", "ARGt",
        "Transferencia alquiler y expensas a alias inmobiliaria.ba",
        {"category": "vivienda", "channel": "cvu", "targetAlias": "inmobiliaria.ba"},
        {"coelsaId": "COELSA-918822", "reference": "Alquiler Octubre"},
        settle_seconds=8,
    ),
    _TxBlueprint(
        "tx-belo-023", 61.5, "swap", "success", "0.00250000", "BTC",
        "Compra DCA mensual de Bitcoin con USDT",
        {"category": "swap", "pairCode": "BTC/USDT", "rate": "92800.00", "direction": "BUY", "fromCurrency": "USDT", "fromAmount": "232.000000"},
        {"debits": [{"currency": "USDT", "amount": "232.000000"}], "credits": [{"currency": "BTC", "amount": "0.00250000"}]},
        settle_seconds=6,
    ),
    _TxBlueprint(
        "tx-belo-024", 68.0, "reward", "success", "3.898000", "USDT",
        "Cashback Belo 2% acumulado en compras del mes",
        {"category": "cashback", "channel": "belo_card", "cashbackPct": "2.0"},
        {"rewardType": "monthly_cashback_summary", "creditedCurrency": "USDT"},
        settle_seconds=2,
    ),
    _TxBlueprint(
        "tx-belo-025", 73.4, "withdrawal", "success", "13.990000", "USDT",
        "Suscripción mensual Spotify + iCloud+",
        {"category": "suscripciones", "channel": "belo_card", "merchant": "Spotify / Apple"},
        {"cardLast4": "4821", "commerce": "APPLE.COM/BILL"},
        settle_seconds=4,
    ),
    _TxBlueprint(
        "tx-belo-026", 79.0, "deposit", "success", "1500.000000", "USDC",
        "Cobro sueldo contractor LATAM vía Gusto",
        {"category": "ingreso", "channel": "crypto_transfer", "network": "Polygon", "sender": "Gusto Global"},
        {"network": "Polygon", "txHash": "0x5f32d1c8a910e442b817c092d113a9f4e2219084"},
        settle_seconds=12,
    ),
    _TxBlueprint(
        "tx-belo-027", 85.2, "swap", "success", "320000.00", "ARGt",
        "Venta de 258.06 USDT a ARGt para gastos en pesos",
        {"category": "swap", "pairCode": "USDT/ARGt", "rate": "1240.00", "direction": "SELL", "fromCurrency": "USDT", "fromAmount": "258.064516"},
        {"debits": [{"currency": "USDT", "amount": "258.064516"}], "credits": [{"currency": "ARGt", "amount": "320000.00"}]},
        settle_seconds=5,
    ),
    _TxBlueprint(
        "tx-belo-028", 92.0, "transfer", "success", "150.000000", "USDT",
        "Envío USDT por red Arbitrum a wallet hardware personal",
        {"category": "ahorro", "channel": "crypto_transfer", "network": "Arbitrum"},
        {"network": "Arbitrum One", "txHash": "0x9e81c44b20f1a773c2290d114e8f3b219c004712"},
        settle_seconds=15,
    ),
    _TxBlueprint(
        "tx-belo-029", 98.5, "withdrawal", "success", "28500.00", "ARGt",
        "Pago QR cena con amigos en Parrilla Don Julio",
        {"category": "gastronomia", "channel": "qr_interoperable", "merchant": "Don Julio"},
        {"qrNetwork": "Transferencias 3.0", "commerce": "PARRILLA DON JULIO"},
        settle_seconds=3,
    ),
    _TxBlueprint(
        "tx-belo-030", 104.0, "deposit", "success", "1490.000000", "USDT",
        "Cobro honorarios UX Product Design vía Deel",
        {"category": "ingreso", "channel": "crypto_transfer", "network": "Arbitrum", "sender": "Deel Payroll"},
        {"network": "Arbitrum One", "txHash": "0x3a7b91e0c445d281f902a11c7e4b209d11834005"},
        settle_seconds=17,
    ),
    _TxBlueprint(
        "tx-belo-031", 110.2, "yield", "success", "3.450000", "USDC",
        "Acreditación mensual de rendimientos USDC (8.00% TNA)",
        {"category": "rendimiento", "apy": "8.00%", "period": "mensual"},
        {"yieldSource": "belo_earn", "currency": "USDC"},
        settle_seconds=1,
    ),
    _TxBlueprint(
        "tx-belo-032", 116.5, "swap", "success", "220.000000", "USDT",
        "Conversión ARGt a USDT aprovechando baja de cotización",
        {"category": "swap", "pairCode": "USDT/ARGt", "rate": "1225.00", "direction": "BUY", "fromCurrency": "ARGt", "fromAmount": "269500.00"},
        {"debits": [{"currency": "ARGt", "amount": "269500.00"}], "credits": [{"currency": "USDT", "amount": "220.000000"}]},
        settle_seconds=5,
    ),
    _TxBlueprint(
        "tx-belo-033", 125.0, "withdrawal", "success", "92400.00", "ARGt",
        "Compra en Supermercado Carrefour Market",
        {"category": "supermercado", "channel": "belo_card", "merchant": "Carrefour"},
        {"cardLast4": "4821", "commerce": "CARREFOUR EXPRESS"},
        settle_seconds=3,
    ),
    _TxBlueprint(
        "tx-belo-034", 132.0, "deposit", "success", "1450.000000", "USDT",
        "Cobro honorarios UX Product Design vía Deel",
        {"category": "ingreso", "channel": "crypto_transfer", "network": "Arbitrum", "sender": "Deel Payroll"},
        {"network": "Arbitrum One", "txHash": "0x6d12f0a8b773c441e901b22d8f4a3c190e772310"},
        settle_seconds=15,
    ),
    _TxBlueprint(
        "tx-belo-035", 139.5, "swap", "success", "0.06500000", "ETH",
        "Compra de Ethereum para diversificación de cartera",
        {"category": "swap", "pairCode": "ETH/USDT", "rate": "3280.00", "direction": "BUY", "fromCurrency": "USDT", "fromAmount": "213.200000"},
        {"debits": [{"currency": "USDT", "amount": "213.200000"}], "credits": [{"currency": "ETH", "amount": "0.06500000"}]},
        settle_seconds=6,
    ),
    _TxBlueprint(
        "tx-belo-036", 148.0, "deposit", "success", "385000.00", "ARGt",
        "Transferencia CVU entrante por workshop UX en Buenos Aires",
        {"category": "ingreso", "channel": "cvu", "senderAlias": "agencia.palermo.ars"},
        {"cvuTarget": "0000007900273451982011", "coelsaId": "COELSA-882104"},
        settle_seconds=7,
    ),
    _TxBlueprint(
        "tx-belo-037", 155.3, "yield", "success", "1.080000", "DAI",
        "Acreditación mensual de rendimientos DAI (7.00% TNA)",
        {"category": "rendimiento", "apy": "7.00%", "period": "mensual"},
        {"yieldSource": "belo_earn", "currency": "DAI"},
        settle_seconds=1,
    ),
    _TxBlueprint(
        "tx-belo-038", 162.0, "deposit", "success", "1420.000000", "USDT",
        "Cobro honorarios UX Product Design vía Deel",
        {"category": "ingreso", "channel": "crypto_transfer", "network": "Arbitrum", "sender": "Deel Payroll"},
        {"network": "Arbitrum One", "txHash": "0x4c90a1b7d223e881f409c11a6d2e8b701a993102"},
        settle_seconds=14,
    ),
    _TxBlueprint(
        "tx-belo-039", 170.5, "swap", "success", "185.500000", "DAI",
        "Conversión ARGt a DAI para diversificar stablecoins",
        {"category": "swap", "pairCode": "DAI/ARGt", "rate": "1195.00", "direction": "BUY", "fromCurrency": "ARGt", "fromAmount": "221672.50"},
        {"debits": [{"currency": "ARGt", "amount": "221672.50"}], "credits": [{"currency": "DAI", "amount": "185.500000"}]},
        settle_seconds=5,
    ),
    _TxBlueprint(
        "tx-belo-040", 178.0, "deposit", "success", "1400.000000", "USDC",
        "Primer cobro contractor internacional en Belo",
        {"category": "ingreso", "channel": "crypto_transfer", "network": "Base", "sender": "Gusto Global"},
        {"network": "Base", "txHash": "0x1a09b2c8d334e771f502a88c9d1e4b602f881009"},
        settle_seconds=13,
    ),
)


# Gastos cotidianos (6 meses) para que la cuenta se vea como una real: alquiler,
# súper semanal, servicios, transporte, salidas y suscripciones, en pesos (ARGt).
# Deterministas (sin azar) para que tests, fixture y demo den siempre lo mismo.
# Junto con los movimientos de arriba dan un gasto de ~US$840/mes, como el perfil.
_ROUTINE: tuple[tuple[int, str, str, str, dict[str, Any]], ...] = (
    # (día del mes, tipo, monto base ARGt, descripción, metadata)
    (5, "transfer", "512000", "Alquiler depto Palermo (transferencia CVU)", {"category": "vivienda", "channel": "cvu", "targetAlias": "inmo.palermo"}),
    (6, "withdrawal", "58400", "Supermercado Coto con tarjeta Belo", {"category": "supermercado", "channel": "belo_card", "merchant": "Coto"}),
    (9, "withdrawal", "31200", "Edesur · factura de luz", {"category": "servicios", "channel": "debito", "merchant": "Edesur"}),
    (10, "withdrawal", "12800", "Carga SUBE", {"category": "transporte", "channel": "qr", "merchant": "SUBE"}),
    (12, "withdrawal", "23400", "Cena en Don Julio con QR Belo", {"category": "gastronomia", "channel": "qr", "merchant": "Don Julio"}),
    (13, "withdrawal", "61900", "Supermercado Carrefour con tarjeta Belo", {"category": "supermercado", "channel": "belo_card", "merchant": "Carrefour"}),
    (14, "withdrawal", "26900", "Telecentro · internet hogar", {"category": "servicios", "channel": "debito", "merchant": "Telecentro"}),
    (16, "withdrawal", "9900", "Spotify Premium", {"category": "suscripciones", "channel": "belo_card", "merchant": "Spotify"}),
    (17, "withdrawal", "12800", "Carga SUBE", {"category": "transporte", "channel": "qr", "merchant": "SUBE"}),
    (19, "withdrawal", "18700", "Café y almuerzo en Le Pain Quotidien", {"category": "gastronomia", "channel": "qr", "merchant": "Le Pain Quotidien"}),
    (20, "withdrawal", "55300", "Supermercado Día con QR Belo", {"category": "supermercado", "channel": "qr", "merchant": "Día"}),
    (22, "withdrawal", "14500", "Netflix", {"category": "suscripciones", "channel": "belo_card", "merchant": "Netflix"}),
    (24, "withdrawal", "21600", "Metrogas · factura de gas", {"category": "servicios", "channel": "debito", "merchant": "Metrogas"}),
    (25, "withdrawal", "29800", "Salida con amigos en Palermo", {"category": "gastronomia", "channel": "belo_card", "merchant": "Bar Uptown"}),
    (27, "withdrawal", "60700", "Supermercado Coto con tarjeta Belo", {"category": "supermercado", "channel": "belo_card", "merchant": "Coto"}),
)


def _routine_blueprints() -> tuple[_TxBlueprint, ...]:
    """Repite los gastos cotidianos en los últimos 6 meses (más inflación suave)."""
    out: list[_TxBlueprint] = []
    n = 0
    for month in range(6):  # 0 = mes actual
        # Los meses anteriores fueron un poco más baratos (~2,5 % por mes).
        factor = Decimal("1") - Decimal("0.025") * month
        for day, tx_type, base, desc, meta in _ROUTINE:
            # Mes actual: solo lo que ya pasó (el último 28 de noviembre → día ≤ 27).
            days_ago = month * 30 + (28 - day) + 0.4
            if days_ago <= 0.3 or days_ago >= 179.5:
                continue
            # Sin duplicar el alquiler de oct/nov (ya están en los movimientos de arriba).
            if meta["category"] == "vivienda" and month < 2:
                continue
            n += 1
            amount = (Decimal(base) * factor).quantize(Decimal("100"), rounding=ROUND_HALF_UP)
            receipt = (
                {"cardLast4": "4821", "commerce": meta.get("merchant", "").upper()}
                if meta.get("channel") == "belo_card"
                else {"coelsaId": f"COELSA-{700000 + n}"}
                if meta.get("channel") == "cvu"
                else {"reference": f"RB-{500000 + n}"}
            )
            out.append(
                _TxBlueprint(
                    f"tx-belo-r{n:03d}", days_ago, tx_type, "success",
                    f"{amount}.00", "ARGt", desc, dict(meta), receipt, settle_seconds=3,
                )
            )
    return tuple(out)


# Todos los movimientos, del más reciente al más viejo.
_ALL_BLUEPRINTS: tuple[_TxBlueprint, ...] = tuple(
    sorted((*_TX_BLUEPRINTS, *_routine_blueprints()), key=lambda bp: bp.days_ago)
)


def _materialize_transactions(ref_now: datetime) -> list[dict[str, Any]]:
    items: list[dict[str, Any]] = []
    for bp in _ALL_BLUEPRINTS:
        created_dt = ref_now - timedelta(days=bp.days_ago)
        updated_dt = created_dt + timedelta(seconds=bp.settle_seconds)
        approval_status = "pending" if bp.status == "pending" else "approved"
        items.append({
            "id": bp.tx_id,
            "type": bp.tx_type,
            "status": bp.status,
            "amount": bp.amount,
            "currency": bp.currency,
            "description": bp.description,
            "metadata": dict(bp.metadata),
            "receipt": dict(bp.receipt),
            "approval": {
                "status": approval_status,
                "expiresAt": _iso_utc(created_dt + timedelta(minutes=15)) if bp.status == "pending" else None,
            },
            "createdAt": _iso_utc(created_dt),
            "updatedAt": _iso_utc(updated_dt),
        })
    return items


def _normalize_tx_type_filter(tx_type: str) -> set[str]:
    low = tx_type.strip().lower()
    if low == "withdraw":
        return {"withdrawal", "transfer", "pix_payout"}
    return {low}


def get_mock_transactions(
    limit: int = 50,
    offset: int = 0,
    currency: str | None = None,
    tx_type: str | None = None,
    now: datetime | None = None,
    *,
    from_date: str | None = None,
    to_date: str | None = None,
) -> dict[str, Any]:
    """
    Devuelve el historial simulado de transacciones (~120 movimientos en ~6 meses).

    Soporta paginación (``limit``/``offset``) y filtros opcionales por ``currency``,
    ``tx_type`` y rango de fechas ISO-8601 (``from_date``, ``to_date``).
    """
    ref_now = _resolve_now(now)
    txs = _materialize_transactions(ref_now)

    if currency:
        target_ccy = _canonical_currency(currency).lower()
        txs = [tx for tx in txs if tx["currency"].lower() == target_ccy]

    if tx_type:
        allowed_types = _normalize_tx_type_filter(tx_type)
        txs = [tx for tx in txs if tx["type"].lower() in allowed_types]

    if from_date:
        try:
            from_dt = datetime.fromisoformat(from_date.replace("Z", "+00:00"))
            txs = [
                tx for tx in txs
                if datetime.fromisoformat(tx["createdAt"].replace("Z", "+00:00")) >= from_dt
            ]
        except ValueError:
            pass

    if to_date:
        try:
            to_dt = datetime.fromisoformat(to_date.replace("Z", "+00:00"))
            txs = [
                tx for tx in txs
                if datetime.fromisoformat(tx["createdAt"].replace("Z", "+00:00")) <= to_dt
            ]
        except ValueError:
            pass

    safe_limit = max(1, min(int(limit), 100))
    safe_offset = max(0, int(offset))
    total = len(txs)
    page_items = txs[safe_offset : safe_offset + safe_limit]
    has_more = (safe_offset + len(page_items)) < total

    return {
        "data": page_items,
        "pagination": {
            "limit": safe_limit,
            "offset": safe_offset,
            "total": total,
            "hasMore": has_more,
        },
    }


def get_mock_transaction(
    transaction_id: str,
    now: datetime | None = None,
) -> dict[str, Any]:
    """Busca una transacción simulada por ``id`` o lanza ``BeloToolError``."""
    ref_now = _resolve_now(now)
    for tx in _materialize_transactions(ref_now):
        if tx["id"] == transaction_id:
            return tx
    raise BeloToolError(f"Transacción no encontrada: {transaction_id}")


def get_mock_vaults(
    now: datetime | None = None,
    *,
    currency_code: str | None = None,
) -> dict[str, Any]:
    """
    Devuelve 4 bóvedas de ahorro realistas con la estructura de ``belo_list_vaults``.
    """
    _resolve_now(now)
    vaults: list[dict[str, Any]] = [
        {
            "id": "vault-emergencia",
            "currencyCode": "USDT",
            "balance": "275.000000",
            "isYieldActive": True,
            "rate": "10.00%",
            "earned": {
                "total": "58.400000",
                "today": "0.342466",
                "yesterday": "0.341800",
                "week": "2.396000",
                "month": "10.270000",
                "year": "58.400000",
            },
            "details": {
                "name": "Fondo de emergencia",
                "icon": None,
                "cover": None,
                "description": "Colchón de liquidez en dólares para imprevistos (3 meses)",
                "goalAmount": "2520.000000",
            },
        },
        {
            "id": "vault-bariloche",
            "currencyCode": "ARGt",
            "balance": "115200.00",
            "isYieldActive": True,
            "rate": "34.50%",
            "earned": {
                "total": "64120.00",
                "today": "458.42",
                "yesterday": "457.10",
                "week": "3204.50",
                "month": "13750.00",
                "year": "64120.00",
            },
            "details": {
                "name": "Viaje a Bariloche",
                "icon": None,
                "cover": None,
                "description": "Aéreos, pases Cerro Catedral y cabaña temporada",
                "goalAmount": "640000.00",
            },
        },
        {
            "id": "vault-impuestos",
            "currencyCode": "USDC",
            "balance": "50.000000",
            "isYieldActive": True,
            "rate": "8.00%",
            "earned": {
                "total": "23.150000",
                "today": "0.140274",
                "yesterday": "0.140000",
                "week": "0.981500",
                "month": "4.210000",
                "year": "23.150000",
            },
            "details": {
                "name": "Reserva impositiva",
                "icon": None,
                "cover": None,
                "description": "Monotributo, IIBB y honorarios contables trimestrales",
                "goalAmount": "300.000000",
            },
        },
        {
            "id": "vault-largo-plazo",
            "currencyCode": "BTC",
            "balance": "0.00026000",
            "isYieldActive": True,
            "rate": "0.50%",
            "earned": {
                "total": "0.00001050",
                "today": "0.00000006",
                "yesterday": "0.00000006",
                "week": "0.00000041",
                "month": "0.00000175",
                "year": "0.00001050",
            },
            "details": {
                "name": "Ahorro largo plazo",
                "icon": None,
                "cover": None,
                "description": "Acumulación DCA mensual en Bitcoin sin tocar",
                "goalAmount": "0.00150000",
            },
        },
    ]

    if currency_code:
        target = _canonical_currency(currency_code).lower()
        vaults = [v for v in vaults if v["currencyCode"].lower() == target]

    return {"data": vaults}


def _resolve_pair_price(base_ccy: str, quote_ccy: str) -> Decimal:
    direct_key = f"{base_ccy}/{quote_ccy}"
    if direct_key in _EXPLICIT_PAIR_PRICES:
        return _EXPLICIT_PAIR_PRICES[direct_key]
    if base_ccy in _USD_PRICES and quote_ccy in _USD_PRICES:
        price = _USD_PRICES[base_ccy] / _USD_PRICES[quote_ccy]
        decimals = 8 if quote_ccy in {"BTC", "ETH"} or price < Decimal("0.1") else 2
        return price.quantize(Decimal(f"1e-{decimals}"), rounding=ROUND_HALF_UP)
    raise BeloToolError(f"Par de swap no soportado en modo simulado: {base_ccy}/{quote_ccy}")


def get_mock_swap_preview(
    pair_code: str,
    amount: str | float,
    swap_type: str = "BUY",
    now: datetime | None = None,
    *,
    quote_currency: str | None = None,
) -> dict[str, Any]:
    """
    Calcula una cotización simulada de swap para pares como ``USDT/ARGt``,
    ``USDC/ARGt``, ``ARGt/USDT``, ``BTC/USDT`` o ``ETH/USDT``.
    """
    if "/" not in pair_code:
        raise BeloToolError(f"Formato de par inválido: {pair_code}")

    raw_base, raw_quote = pair_code.split("/", 1)
    base_ccy = _canonical_currency(raw_base)
    quote_ccy = _canonical_currency(raw_quote)
    normalized_pair = f"{base_ccy}/{quote_ccy}"

    normalized_type = swap_type.strip().upper()
    if normalized_type not in {"BUY", "SELL"}:
        raise BeloToolError(f"Tipo de swap inválido: {swap_type}")

    try:
        dec_amount = Decimal(str(amount))
    except (InvalidOperation, ValueError) as exc:
        raise BeloToolError(f"Monto inválido para swap: {amount}") from exc

    if dec_amount <= 0:
        raise BeloToolError("El monto del swap debe ser mayor a cero.")

    price = _resolve_pair_price(base_ccy, quote_ccy)
    base_decimals = _CURRENCY_DECIMALS.get(base_ccy, 6)
    quote_decimals = _CURRENCY_DECIMALS.get(quote_ccy, 2)
    price_decimals = 8 if price < Decimal("1") else 2

    if quote_currency and _canonical_currency(quote_currency) == quote_ccy:
        quote_amt = dec_amount
        base_amt = quote_amt / price
    else:
        base_amt = dec_amount
        quote_amt = base_amt * price

    base_str = _fmt_decimal(base_amt, base_decimals)
    quote_str = _fmt_decimal(quote_amt, quote_decimals)
    price_str = _fmt_decimal(price, price_decimals)
    fee_str = _fmt_decimal(Decimal("0"), quote_decimals)

    debit_ccy = quote_ccy if normalized_type == "BUY" else base_ccy
    debit_amt = quote_str if normalized_type == "BUY" else base_str

    ref_now = _resolve_now(now)
    expires_at = _iso_utc(ref_now + timedelta(minutes=5))
    quote_id = f"quote-sim-{base_ccy.lower()}-{quote_ccy.lower()}-{int(ref_now.timestamp())}"

    return {
        "id": quote_id,
        "status": "quoted",
        "pairCode": normalized_pair,
        "type": normalized_type,
        "price": price_str,
        "baseCurrency": base_ccy,
        "quoteCurrency": quote_ccy,
        "baseAmount": base_str,
        "quoteAmount": quote_str,
        "fee": fee_str,
        "expiresAt": expires_at,
        "debits": [{"currency": debit_ccy, "amount": debit_amt}],
    }


def get_simulated_belo_summary(now: datetime | None = None) -> dict[str, Any]:
    """
    Resume saldos, bóvedas y actividad de ``@sofi.belo`` para dashboards y agentes.
    """
    ref_now = _resolve_now(now)
    rate = Decimal(str(SIMULATED_RATE_ARS_PER_USD))

    balances_data = get_mock_balances(now=ref_now)["data"]
    vaults_data = get_mock_vaults(now=ref_now)["data"]
    # Todo el historial (la API pagina de a 100; el resumen mira los 6 meses).
    txs_data = _materialize_transactions(ref_now)

    pesos_ars = Decimal("0")
    dolares_usd = Decimal("0")
    for b in balances_data:
        ccy = b["currencyCode"]
        avail = Decimal(b["available"])
        if ccy in _ARS_CODES:
            pesos_ars += avail
        elif ccy in _USD_STABLECOINS:
            dolares_usd += avail

    pesos_usd = pesos_ars / rate if rate > 0 else Decimal("0")

    rend_usd = Decimal("0")
    vaults_total_usd = Decimal("0")
    for v in vaults_data:
        bal = Decimal(v["balance"])
        ccy = v["currencyCode"]
        vault_usd = _to_usd_equivalent(bal, ccy, rate)
        vaults_total_usd += vault_usd
        if ccy in _ARS_CODES or ccy in _USD_STABLECOINS:
            rend_usd += vault_usd

    income_usd = Decimal("0")
    spend_usd = Decimal("0")
    for tx in txs_data:
        if tx["status"] != "success":
            continue
        amt = abs(Decimal(tx["amount"]))
        usd_eq = _to_usd_equivalent(amt, tx["currency"], rate)
        if tx["type"] == "deposit":
            income_usd += usd_eq
        elif tx["type"] in {"withdrawal", "transfer", "pix_payout"}:
            spend_usd += usd_eq

    top_movements = [
        {
            "id": tx["id"],
            "type": tx["type"],
            "status": tx["status"],
            "amount": tx["amount"],
            "currency": tx["currency"],
            "description": tx["description"],
            "createdAt": tx["createdAt"],
        }
        for tx in txs_data[:5]
    ]

    return {
        "belotag": SIMULATED_BELOTAG,
        "rate": SIMULATED_RATE_ARS_PER_USD,
        "pesos_ars": float(pesos_ars.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)),
        "pesos_usd": float(pesos_usd.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)),
        "dolares_usd": float(dolares_usd.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)),
        "rend_usd": float(rend_usd.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)),
        "vaults_total_usd": float(vaults_total_usd.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)),
        "income_usd": float(income_usd.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)),
        "spend_usd": float(spend_usd.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)),
        "currencies_count": len(balances_data),
        "transactions_count": len(txs_data),
        "top_movements": top_movements,
    }


class SimulatedBeloMCPClient:
    """
    Cliente MCP asíncrono compatible con ``BeloMCPClient.call_tool`` para modo simulado.

    Despacha las herramientas de lectura (``belo_get_balances``,
    ``belo_list_transactions``, ``belo_get_transaction``, ``belo_list_vaults``,
    ``belo_preview_swap``) usando los fixtures de ``@sofi.belo`` y bloquea
    ejecuciones reales como ``belo_confirm_swap``.
    """

    def __init__(self, now: datetime | None = None) -> None:
        self.now = now

    async def connect(self) -> None:
        """No-op para compatibilidad con ``BeloMCPClient``."""

    async def close(self) -> None:
        """No-op para compatibilidad con ``BeloMCPClient``."""

    async def __aenter__(self) -> SimulatedBeloMCPClient:
        await self.connect()
        return self

    async def __aexit__(self, *exc: Any) -> None:
        await self.close()

    async def call_tool(
        self,
        name: str,
        arguments: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        """Despacha un tool MCP de belo contra los datos simulados."""
        args = arguments or {}

        if name == "belo_get_balances":
            currency_code = (
                args.get("currencyCode")
                or args.get("currency_code")
                or args.get("currency")
            )
            return get_mock_balances(currency_code=currency_code, now=self.now)

        if name == "belo_list_transactions":
            limit = int(args.get("limit", 50))
            if "offset" in args and args["offset"] is not None:
                offset = int(args["offset"])
            elif "page" in args and args["page"] is not None:
                page = max(1, int(args["page"]))
                offset = (page - 1) * limit
            else:
                offset = 0
            return get_mock_transactions(
                limit=limit,
                offset=offset,
                currency=args.get("currency"),
                tx_type=args.get("type") or args.get("tx_type"),
                now=self.now,
                from_date=args.get("from") or args.get("from_date"),
                to_date=args.get("to") or args.get("to_date"),
            )

        if name == "belo_get_transaction":
            tx_id = args.get("transactionId") or args.get("transaction_id") or args.get("id")
            if not tx_id:
                raise BeloToolError("Falta transactionId para consultar la transacción.")
            return get_mock_transaction(str(tx_id), now=self.now)

        if name == "belo_list_vaults":
            currency_code = args.get("currencyCode") or args.get("currency_code")
            return get_mock_vaults(now=self.now, currency_code=currency_code)

        if name == "belo_preview_swap":
            pair_code = args.get("pairCode") or args.get("pair_code")
            amount = args.get("quoteAmount") or args.get("amount")
            if not pair_code or amount is None:
                raise BeloToolError("Faltan parámetros requeridos (pairCode, quoteAmount) para cotizar swap.")
            swap_type = args.get("type") or args.get("swap_type") or "BUY"
            quote_currency = args.get("quoteCurrency") or args.get("quote_currency")
            return get_mock_swap_preview(
                pair_code=str(pair_code),
                amount=amount,
                swap_type=str(swap_type),
                now=self.now,
                quote_currency=str(quote_currency) if quote_currency else None,
            )

        if name == "belo_confirm_swap":
            raise BeloToolError("Modo simulado: las ejecuciones reales requieren tu cuenta Belo conectada.")

        raise BeloToolError(f"Tool MCP no soportado en modo simulado: {name}")


__all__ = [
    "SIMULATED_BELOTAG",
    "SIMULATED_RATE_ARS_PER_USD",
    "SimulatedBeloMCPClient",
    "get_mock_balances",
    "get_mock_transaction",
    "get_mock_transactions",
    "get_mock_vaults",
    "get_mock_swap_preview",
    "get_simulated_belo_summary",
]
