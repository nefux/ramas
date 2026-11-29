"""Tests para los datos simulados de Belo MCP y ``SimulatedBeloMCPClient``."""

from __future__ import annotations

import json
from datetime import datetime, timezone
from decimal import Decimal
from pathlib import Path

import pytest

from api._ramas.belo_mock_data import (
    SIMULATED_BELOTAG,
    SIMULATED_RATE_ARS_PER_USD,
    SimulatedBeloMCPClient,
    get_mock_balances,
    get_mock_swap_preview,
    get_mock_transaction,
    get_mock_transactions,
    get_mock_vaults,
    get_simulated_belo_summary,
)
from belo_mcp.bridge import BeloRamasBridge
from belo_mcp.client import BeloToolError
from belo_mcp.tools import BeloTools

FIXED_NOW = datetime(2026, 11, 28, 23, 55, 0, tzinfo=timezone.utc)
FIXTURE_PATH = Path(__file__).resolve().parents[1] / "_ramas" / "fixtures" / "belo_sample_responses.json"


@pytest.fixture
def anyio_backend() -> str:
    return "asyncio"


@pytest.mark.anyio
async def test_balances_schema_and_filtering() -> None:
    client = SimulatedBeloMCPClient(now=FIXED_NOW)
    res = await client.call_tool("belo_get_balances")
    assert isinstance(res, dict)
    data = res["data"]
    assert len(data) == 6

    codes = {item["currencyCode"] for item in data}
    assert codes == {"ARGt", "USDT", "USDC", "DAI", "BTC", "ETH"}

    for item in data:
        assert isinstance(item["available"], str)
        assert isinstance(item["decimals"], int)
        assert isinstance(item["name"], str) and item["name"]
        assert item["type"] in {"fiat_token", "stablecoin", "crypto"}
        assert {"rate", "extraYield", "totalYield"} <= set(item["yield"].keys())
        assert {"total", "today", "yesterday", "week", "month", "year"} <= set(item["earned"].keys())
        assert all(isinstance(v, str) for v in item["earned"].values())

    usdt_only = await client.call_tool("belo_get_balances", {"currencyCode": "usdt"})
    assert len(usdt_only["data"]) == 1
    assert usdt_only["data"][0]["currencyCode"] == "USDT"


@pytest.mark.anyio
async def test_transactions_volume_chronology_pagination_and_filters() -> None:
    client = SimulatedBeloMCPClient(now=FIXED_NOW)
    res = await client.call_tool("belo_list_transactions", {"limit": 50, "offset": 0})
    txs = res["data"]
    pagination = res["pagination"]

    # 40 movimientos destacados + gastos cotidianos de 6 meses = 128.
    assert len(txs) == 50
    assert pagination == {"limit": 50, "offset": 0, "total": 128, "hasMore": True}

    # Para orden, antigüedad y tipos se mira el historial completo (páginas de 100).
    rest = await client.call_tool("belo_list_transactions", {"limit": 100, "offset": 100})
    first = await client.call_tool("belo_list_transactions", {"limit": 100, "offset": 0})
    txs = first["data"] + rest["data"]
    assert len(txs) == 128 and rest["pagination"]["hasMore"] is False

    timestamps = [datetime.fromisoformat(tx["createdAt"].replace("Z", "+00:00")) for tx in txs]
    assert timestamps == sorted(timestamps, reverse=True)
    span_days = (timestamps[0] - timestamps[-1]).total_seconds() / 86400
    assert span_days >= 170

    statuses = {tx["status"] for tx in txs}
    assert "success" in statuses
    assert "pending" in statuses
    pending = [tx for tx in txs if tx["status"] == "pending"]
    assert 1 <= len(pending) <= 2

    types = {tx["type"] for tx in txs}
    assert {"deposit", "swap", "withdrawal", "transfer", "pix_payout", "yield", "reward"} <= types

    for tx in txs:
        assert isinstance(tx["id"], str) and tx["id"]
        assert isinstance(tx["amount"], str) and Decimal(tx["amount"]) > 0
        assert isinstance(tx["description"], str) and tx["description"]
        assert isinstance(tx["metadata"], dict)
        assert isinstance(tx["receipt"], dict)
        assert isinstance(tx["approval"], dict)
        assert tx["createdAt"].endswith("Z")
        assert tx["updatedAt"].endswith("Z")

    page1 = await client.call_tool("belo_list_transactions", {"limit": 15, "offset": 0})
    page2 = await client.call_tool("belo_list_transactions", {"limit": 15, "offset": 15})
    page3 = await client.call_tool("belo_list_transactions", {"limit": 15, "offset": 30})
    assert len(page1["data"]) == 15 and page1["pagination"]["hasMore"] is True
    assert len(page2["data"]) == 15 and page2["pagination"]["hasMore"] is True
    assert len(page3["data"]) == 15 and page3["pagination"]["hasMore"] is True
    seen_ids = [tx["id"] for p in (page1, page2, page3) for tx in p["data"]]
    assert len(set(seen_ids)) == 45

    usdt_txs = await client.call_tool("belo_list_transactions", {"currency": "usdt"})
    assert len(usdt_txs["data"]) > 0
    assert all(tx["currency"] == "USDT" for tx in usdt_txs["data"])

    deposits = await client.call_tool("belo_list_transactions", {"type": "deposit"})
    assert len(deposits["data"]) >= 8
    assert all(tx["type"] == "deposit" for tx in deposits["data"])

    withdrawals = await client.call_tool("belo_list_transactions", {"type": "WITHDRAW"})
    assert len(withdrawals["data"]) >= 10
    assert all(tx["type"] in {"withdrawal", "transfer", "pix_payout"} for tx in withdrawals["data"])


@pytest.mark.anyio
async def test_get_transaction_and_unknown_id_error() -> None:
    client = SimulatedBeloMCPClient(now=FIXED_NOW)
    tx = await client.call_tool("belo_get_transaction", {"transactionId": "tx-belo-005"})
    assert tx["id"] == "tx-belo-005"
    assert tx["type"] == "swap"
    assert tx["metadata"]["pairCode"] == "USDT/ARGt"

    with pytest.raises(BeloToolError, match="Transacción no encontrada: tx-inexistente"):
        await client.call_tool("belo_get_transaction", {"transactionId": "tx-inexistente"})


@pytest.mark.anyio
async def test_vaults_schema_and_names() -> None:
    client = SimulatedBeloMCPClient(now=FIXED_NOW)
    res = await client.call_tool("belo_list_vaults")
    vaults = res["data"]
    assert len(vaults) == 4

    names = {v["details"]["name"] for v in vaults}
    assert names == {
        "Fondo de emergencia",
        "Viaje a Bariloche",
        "Reserva impositiva",
        "Ahorro largo plazo",
    }

    for v in vaults:
        assert isinstance(v["id"], str)
        assert isinstance(v["balance"], str) and Decimal(v["balance"]) > 0
        assert v["currencyCode"] in {"ARGt", "USDT", "USDC", "BTC"}
        assert v["isYieldActive"] is True
        assert isinstance(v["rate"], str) and v["rate"].endswith("%")
        assert {"total", "today", "yesterday", "week", "month", "year"} <= set(v["earned"].keys())
        assert {"name", "description", "goalAmount"} <= set(v["details"].keys())


@pytest.mark.anyio
async def test_preview_swap_pairs_and_safety_guards() -> None:
    client = SimulatedBeloMCPClient(now=FIXED_NOW)

    q_usdt = await client.call_tool(
        "belo_preview_swap",
        {"pairCode": "USDT/ARGt", "quoteAmount": "100.00", "quoteCurrency": "USDT", "type": "BUY"},
    )
    assert q_usdt["status"] == "quoted"
    assert q_usdt["pairCode"] == "USDT/ARGt"
    assert q_usdt["type"] == "BUY"
    assert q_usdt["price"] == "1280.00"
    assert q_usdt["baseAmount"] == "100.000000"
    assert q_usdt["quoteAmount"] == "128000.00"
    assert q_usdt["fee"] == "0.00"
    assert q_usdt["expiresAt"].endswith("Z")

    q_ars_input = await client.call_tool(
        "belo_preview_swap",
        {"pairCode": "USDT/ARGt", "quoteAmount": "128000.00", "quoteCurrency": "ARGt", "type": "BUY"},
    )
    assert q_ars_input["baseAmount"] == "100.000000"
    assert q_ars_input["quoteAmount"] == "128000.00"

    q_btc = get_mock_swap_preview("BTC/USDT", 0.01, "BUY", now=FIXED_NOW)
    assert q_btc["pairCode"] == "BTC/USDT"
    assert Decimal(q_btc["quoteAmount"]) == Decimal("964.000000")

    q_eth = get_mock_swap_preview("ETH/USDT", "0.5", "SELL", now=FIXED_NOW)
    assert q_eth["pairCode"] == "ETH/USDT"
    assert q_eth["type"] == "SELL"
    assert Decimal(q_eth["quoteAmount"]) == Decimal("1710.000000")

    q_rev = get_mock_swap_preview("ARGt/USDT", "12850", "SELL", now=FIXED_NOW)
    assert q_rev["pairCode"] == "ARGt/USDT"
    assert Decimal(q_rev["quoteAmount"]) > Decimal("9.9")

    with pytest.raises(
        BeloToolError,
        match="Modo simulado: las ejecuciones reales requieren tu cuenta Belo conectada.",
    ):
        await client.call_tool("belo_confirm_swap", {"transactionId": q_usdt["id"]})

    with pytest.raises(BeloToolError):
        await client.call_tool("belo_unknown_tool", {})


@pytest.mark.anyio
async def test_belo_tools_and_ramas_bridge_integration() -> None:
    async with SimulatedBeloMCPClient(now=FIXED_NOW) as client:
        tools = BeloTools(client)
        balances = await tools.get_balances()
        txs = await tools.list_transactions(page=1, limit=20)
        tx_single = await tools.get_transaction("tx-belo-006")
        vaults = await tools.list_vaults()
        quote = await tools.preview_swap("USDC/ARGt", "50.00", "USDC", "BUY")

        assert len(balances) == 6
        assert len(txs) == 20
        assert tx_single.id == "tx-belo-006"
        assert len(vaults) == 4
        assert quote.pair_code == "USDC/ARGt"

        bridge = BeloRamasBridge(tools, default_rate=Decimal("1280"))
        live_rate = await bridge.get_live_rate()
        assert live_rate == Decimal("1280.00")

        account = await bridge.get_account(belotag=SIMULATED_BELOTAG)
        assert account.mode == "belo"
        assert account.belotag == SIMULATED_BELOTAG
        assert account.rate == SIMULATED_RATE_ARS_PER_USD
        assert account.pesos == 788.0
        assert account.dolares == 871.0
        assert account.rendimiento == 415.0

        profile = await bridge.get_profile(limit=50)
        assert profile.rate == SIMULATED_RATE_ARS_PER_USD
        assert profile.income > 1000.0
        assert profile.spend > 50.0
        assert profile.income_every in {"cada 15 días", "una vez por mes"}


def test_summary_and_sample_fixture_consistency() -> None:
    summary = get_simulated_belo_summary(now=FIXED_NOW)
    assert summary["belotag"] == SIMULATED_BELOTAG
    assert summary["rate"] == SIMULATED_RATE_ARS_PER_USD
    assert summary["currencies_count"] == 6
    assert summary["transactions_count"] == 128
    assert summary["pesos_ars"] == 1008640.0
    assert summary["pesos_usd"] == 788.0
    assert summary["dolares_usd"] == 871.0
    assert summary["vaults_total_usd"] > summary["rend_usd"] > 0
    assert summary["income_usd"] > summary["spend_usd"] > 0
    assert len(summary["top_movements"]) == 5

    assert FIXTURE_PATH.exists()
    fixture = json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))
    assert {"generatedAt", "summary", "balances", "transactions", "vaults", "preview_swap"} <= set(
        fixture.keys()
    )
    assert fixture["balances"] == get_mock_balances(now=FIXED_NOW)
    assert fixture["transactions"] == get_mock_transactions(limit=50, offset=0, now=FIXED_NOW)
    assert fixture["vaults"] == get_mock_vaults(now=FIXED_NOW)
    assert fixture["summary"] == summary
    assert get_mock_transaction("tx-belo-001", now=FIXED_NOW)["id"] == "tx-belo-001"
