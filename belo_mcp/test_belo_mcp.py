"""
Tests para el módulo belo_mcp.

Incluye:
1. Tests unitarios (offline, usando httpx.MockTransport) para cliente OAuth/JSON-RPC
   y los 7 tools tipados en BeloTools.
2. Tests de integración en vivo (opcionales, se ejecutan si existe
   ~/.belo_mcp_tokens.json y BELO_LIVE_TEST=1).

Ejecutar desde ramas-repo:
    pytest belo_mcp/test_belo_mcp.py -v
    BELO_LIVE_TEST=1 pytest belo_mcp/test_belo_mcp.py -v
"""

import asyncio
import json
import os
import tempfile
import unittest
from pathlib import Path

import httpx

from .bridge import BeloRamasBridge
from .client import BeloMCPClient, BeloToolError, TOKEN_FILE
from .tools import BeloTools


def _mcp_json_response(result_obj: dict) -> httpx.Response:
    return httpx.Response(
        200,
        json={
            "jsonrpc": "2.0",
            "id": 1,
            "result": {
                "structuredContent": result_obj,
                "content": [{"type": "text", "text": json.dumps(result_obj)}],
            },
        },
    )


def _make_mock_router_client(tool_router, token_file: Path) -> BeloMCPClient:
    def handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content.decode("utf-8"))
        if body.get("method") != "tools/call":
            return httpx.Response(200, json={"jsonrpc": "2.0", "id": body.get("id"), "result": {}})
        name = body["params"]["name"]
        args = body["params"].get("arguments", {})
        return _mcp_json_response(tool_router(name, args))

    client = BeloMCPClient(token_file=token_file)
    client._access_token = "mock-token"
    client._http = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    return client


# ─── Helpers para mockear transporte HTTP MCP ────────────────────

def _make_mock_client(handler, token_file: Path) -> BeloMCPClient:
    """Construye un BeloMCPClient conectado a un httpx.MockTransport."""
    client = BeloMCPClient(token_file=token_file)
    client._access_token = "initial-access-token"
    client._refresh_token = "initial-refresh-token"
    client._client_id = "dyn_test_client"
    client._token_endpoint = "https://bifrost.belo.app/oauth/token"
    client._http = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    return client


# ─── 1. Tests unitarios de BeloMCPClient ─────────────────────────

class TestBeloMCPClient(unittest.TestCase):
    def test_token_save_and_load_roundtrip(self):
        with tempfile.TemporaryDirectory() as tmp:
            token_path = Path(tmp) / "tokens.json"
            client = BeloMCPClient(token_file=token_path)
            client._access_token = "acc-123"
            client._refresh_token = "ref-456"
            client._client_id = "cid-789"
            client._token_endpoint = "https://bifrost.belo.app/oauth/token"
            client._save_tokens()

            reloaded = BeloMCPClient(token_file=token_path)
            self.assertTrue(reloaded._load_tokens())
            self.assertEqual(reloaded._access_token, "acc-123")
            self.assertEqual(reloaded._refresh_token, "ref-456")
            self.assertEqual(reloaded._client_id, "cid-789")

    def test_sse_response_and_session_header(self):
        async def run():
            with tempfile.TemporaryDirectory() as tmp:
                def handler(request: httpx.Request) -> httpx.Response:
                    sse = (
                        "event: message\r\n"
                        'data: {"jsonrpc":"2.0","id":1,"result":{"content":[{"type":"text","text":"{\\"data\\":[]}"}]}}\r\n\r\n'
                    )
                    return httpx.Response(
                        200,
                        text=sse,
                        headers={
                            "content-type": "text/event-stream",
                            "mcp-session-id": "sess-abc",
                        },
                    )

                client = _make_mock_client(handler, Path(tmp) / "tokens.json")
                try:
                    res = await client.call_tool("belo_list_vaults")
                    self.assertEqual(res, {"data": []})
                    self.assertEqual(client._mcp_session_id, "sess-abc")
                finally:
                    await client.close()

        asyncio.run(run())

    def test_401_triggers_refresh_and_retries(self):
        async def run():
            with tempfile.TemporaryDirectory() as tmp:
                calls = []

                def handler(request: httpx.Request) -> httpx.Response:
                    calls.append(str(request.url))
                    if request.url.host == "bifrost.belo.app":
                        return httpx.Response(
                            200,
                            json={
                                "access_token": "new-access-token",
                                "refresh_token": "new-refresh-token",
                            },
                        )

                    auth = request.headers.get("authorization")
                    if auth == "Bearer initial-access-token":
                        return httpx.Response(401, json={"error": "expired"})

                    self.assertEqual(auth, "Bearer new-access-token")
                    return httpx.Response(
                        200,
                        json={
                            "jsonrpc": "2.0",
                            "id": 1,
                            "result": {
                                "structuredContent": {"data": []},
                                "content": [{"type": "text", "text": '{"data": []}'}],
                            },
                        },
                        headers={"mcp-session-id": "sess-refreshed"},
                    )

                token_path = Path(tmp) / "tokens.json"
                client = _make_mock_client(handler, token_path)
                try:
                    res = await client.call_tool("belo_list_vaults")
                    self.assertEqual(res, {"data": []})
                    self.assertEqual(client._access_token, "new-access-token")
                    self.assertEqual(client._mcp_session_id, "sess-refreshed")
                    saved = json.loads(token_path.read_text())
                    self.assertEqual(saved["access_token"], "new-access-token")
                    self.assertEqual(saved["refresh_token"], "new-refresh-token")
                    self.assertEqual(len(calls), 3)
                finally:
                    await client.close()

        asyncio.run(run())

    def test_tool_is_error_raises_belo_tool_error(self):
        async def run():
            with tempfile.TemporaryDirectory() as tmp:
                def handler(request: httpx.Request) -> httpx.Response:
                    return httpx.Response(
                        200,
                        json={
                            "jsonrpc": "2.0",
                            "id": 1,
                            "result": {
                                "isError": True,
                                "content": [
                                    {
                                        "type": "text",
                                        "text": "belo call failed: Insufficient balance",
                                    }
                                ],
                            },
                        },
                    )

                client = _make_mock_client(handler, Path(tmp) / "tokens.json")
                try:
                    with self.assertRaises(BeloToolError) as ctx:
                        await client.call_tool("belo_preview_swap", {"pairCode": "USDT/ARGt"})
                    self.assertIn("Insufficient balance", str(ctx.exception))
                finally:
                    await client.close()

        asyncio.run(run())

    def test_jsonrpc_error_raises_runtime_error(self):
        async def run():
            with tempfile.TemporaryDirectory() as tmp:
                def handler(request: httpx.Request) -> httpx.Response:
                    return httpx.Response(
                        200,
                        json={
                            "jsonrpc": "2.0",
                            "id": 1,
                            "error": {"code": -32602, "message": "Invalid params"},
                        },
                    )

                client = _make_mock_client(handler, Path(tmp) / "tokens.json")
                try:
                    with self.assertRaises(RuntimeError) as ctx:
                        await client.call_tool("belo_get_balances")
                    self.assertIn("Invalid params", str(ctx.exception))
                finally:
                    await client.close()

        asyncio.run(run())

    def test_rate_limited_retries_with_backoff(self):
        async def run():
            with tempfile.TemporaryDirectory() as tmp:
                attempts = {"n": 0}

                def handler(request: httpx.Request) -> httpx.Response:
                    attempts["n"] += 1
                    if attempts["n"] == 1:
                        return httpx.Response(
                            200,
                            json={
                                "jsonrpc": "2.0",
                                "id": 1,
                                "result": {
                                    "isError": True,
                                    "content": [
                                        {
                                            "type": "text",
                                            "text": "belo call failed: Too many requests\ncode: rate_limited",
                                        }
                                    ],
                                },
                            },
                        )
                    return httpx.Response(
                        200,
                        json={
                            "jsonrpc": "2.0",
                            "id": 2,
                            "result": {"structuredContent": {"data": []}},
                        },
                    )

                client = _make_mock_client(handler, Path(tmp) / "tokens.json")
                client.rate_limit_backoff_seconds = 0.0
                try:
                    res = await client.call_tool("belo_list_vaults")
                    self.assertEqual(res, {"data": []})
                    self.assertEqual(attempts["n"], 2)
                finally:
                    await client.close()

        asyncio.run(run())


# ─── 2. Tests unitarios de BeloTools (7 tools core) ──────────────

class TestBeloTools(unittest.TestCase):
    def test_all_seven_tools_parsing_and_string_amounts(self):
        recorded_calls = []

        class StubClient:
            async def call_tool(self, name, arguments=None):
                recorded_calls.append((name, arguments))
                responses = {
                    "belo_get_balances": {
                        "data": [
                            {
                                "currencyCode": "USDT",
                                "name": "Tether USD",
                                "type": "stablecoin",
                                "decimals": 6,
                                "available": "125.500000",
                                "earned": {
                                    "total": "4.200000",
                                    "today": "0.050000",
                                    "month": "1.100000",
                                },
                                "yield": {
                                    "rate": "3.32%",
                                    "extraYield": "6.67%",
                                    "totalYield": "10.00%",
                                },
                            },
                            {
                                "currencyCode": "ARGt",
                                "name": "Argentine Peso Token",
                                "type": "fiat_token",
                                "decimals": 2,
                                "available": "50000.00",
                                "earned": {
                                    "total": "0.00",
                                    "today": "0.00",
                                    "month": "0.00",
                                },
                                "yield": None,
                            },
                        ]
                    },
                    "belo_list_transactions": {
                        "data": [
                            {
                                "id": "tx-uuid-1",
                                "type": "swap",
                                "status": "success",
                                "amount": "10.000000",
                                "currency": "USDT",
                                "metadata": None,
                                "receipt": {
                                    "debits": [{"currency": "ARGt", "amount": "12000.00"}]
                                },
                                "approval": {"status": "approved", "expiresAt": None},
                                "createdAt": "2026-11-28T00:00:00Z",
                                "updatedAt": "2026-11-28T00:00:05Z",
                            }
                        ],
                        "pagination": {
                            "total": 1,
                            "limit": 10,
                            "currentPage": 1,
                            "nextPage": None,
                            "prevPage": None,
                        },
                    },
                    "belo_preview_swap": {
                        "id": "quote-uuid-1",
                        "status": "quoted",
                        "pairCode": "USDT/ARGt",
                        "type": "BUY",
                        "price": "1200.00",
                        "baseAmount": "10.000000",
                        "quoteAmount": "12000.00",
                        "expiresAt": "2026-11-28T00:05:00Z",
                    },
                    "belo_confirm_swap": {
                        "id": "quote-uuid-1",
                        "status": "awaiting_approval",
                        "approvalExpiresAt": "2026-11-28T00:05:00Z",
                    },
                    "belo_get_transaction": {
                        "id": "quote-uuid-1",
                        "type": "swap",
                        "status": "success",
                        "amount": "10.000000",
                        "currency": "USDT",
                        "metadata": None,
                        "receipt": None,
                        "approval": {"status": "approved", "expiresAt": None},
                        "createdAt": "2026-11-28T00:00:00Z",
                        "updatedAt": "2026-11-28T00:00:10Z",
                    },
                    "belo_list_vaults": {
                        "data": [
                            {
                                "id": "1295",
                                "currencyCode": "ARS",
                                "details": {
                                    "name": "Fondo emergencia",
                                    "icon": None,
                                    "cover": None,
                                    "description": "Colchón mensual",
                                    "goalAmount": "500000.00",
                                },
                                "balance": "150000.00",
                                "isYieldActive": True,
                                "rate": "35.00%",
                            }
                        ]
                    },
                    "belo_get_vault": {
                        "id": "1295",
                        "currencyCode": "ARS",
                        "details": {
                            "name": "Fondo emergencia",
                            "icon": None,
                            "cover": None,
                            "description": "Colchón mensual",
                            "goalAmount": "500000.00",
                        },
                        "balance": "150000.00",
                        "isYieldActive": True,
                        "rate": "35.00%",
                        "earned": {
                            "total": "1200.00",
                            "today": "40.00",
                            "yesterday": "39.50",
                            "week": "280.00",
                            "month": "900.00",
                            "year": "1200.00",
                        },
                    },
                }
                return responses[name]

        async def run():
            tools = BeloTools(StubClient())  # type: ignore[arg-type]

            balances = await tools.get_balances()
            self.assertEqual(len(balances), 2)
            self.assertIsInstance(balances[0].available, str)
            self.assertEqual(balances[0].currency, "USDT")
            self.assertEqual(balances[0].available, "125.500000")
            self.assertEqual(balances[0].total_yield, "10.00%")
            self.assertIsNone(balances[1].yield_rate)

            txs = await tools.list_transactions(
                page=2, limit=10, type="swap", from_date="2026-11-01T00:00:00Z", currency="USDT"
            )
            self.assertEqual(len(txs), 1)
            self.assertEqual(txs[0].id, "tx-uuid-1")
            self.assertEqual(txs[0].updated_at, "2026-11-28T00:00:05Z")

            quote = await tools.preview_swap("USDT/ARGt", "12000.00", "ARGt", "BUY")
            self.assertIsInstance(quote.price, str)
            self.assertEqual(quote.base_currency, "USDT")
            self.assertEqual(quote.quote_currency, "ARGt")
            self.assertEqual(quote.base_amount, "10.000000")

            conf = await tools.confirm_swap(quote.id, wait_for_approval=True)
            self.assertEqual(conf.status, "awaiting_approval")

            tx = await tools.get_transaction(quote.id)
            self.assertEqual(tx.status, "success")

            vaults = await tools.list_vaults(currency_code="ARS")
            self.assertEqual(len(vaults), 1)
            self.assertEqual(vaults[0].id, "1295")
            self.assertEqual(vaults[0].goal_amount, "500000.00")

            vault = await tools.get_vault("1295")
            self.assertEqual(vault.earned["total"], "1200.00")

        asyncio.run(run())

        self.assertEqual(
            recorded_calls[1],
            (
                "belo_list_transactions",
                {
                    "page": 2,
                    "limit": 10,
                    "type": "swap",
                    "from": "2026-11-01T00:00:00Z",
                    "currency": "USDT",
                },
            ),
        )
        self.assertEqual(
            recorded_calls[3],
            (
                "belo_confirm_swap",
                {"transactionId": "quote-uuid-1", "waitForApproval": True},
            ),
        )


# ─── 3. Tests unitarios de BeloRamasBridge ───────────────────────

class TestBeloRamasBridge(unittest.TestCase):
    def test_get_account_and_profile_mapping(self):
        async def run():
            def router(name, args):
                if name == "belo_get_balances":
                    return {
                        "data": [
                            {"currencyCode": "ARGt", "available": "1280000.00", "earned": {"total": "0", "today": "0", "month": "0"}},
                            {"currencyCode": "USDT", "available": "500.000000", "earned": {"total": "0", "today": "0", "month": "0"}},
                            {"currencyCode": "USDC", "available": "371.000000", "earned": {"total": "0", "today": "0", "month": "0"}},
                        ]
                    }
                if name == "belo_list_vaults":
                    return {
                        "data": [
                            {"id": "10", "currencyCode": "USDT", "balance": "415.00", "isYieldActive": True, "rate": "8.00%", "details": {"name": "Reserva", "icon": None, "cover": None, "description": None, "goalAmount": None}}
                        ]
                    }
                if name == "belo_preview_swap":
                    return {"id": "q-rate", "status": "quoted", "pairCode": "USDT/ARGt", "type": "BUY", "price": "1280.00", "baseAmount": "1.00", "quoteAmount": "1280.00", "expiresAt": "2026-11-28T10:00:00Z"}
                if name == "belo_list_transactions":
                    return {
                        "data": [
                            {"id": "t1", "type": "deposit", "status": "success", "amount": "1200.00", "currency": "USDT", "createdAt": "2026-10-03T12:00:00Z", "updatedAt": "2026-10-03T12:00:01Z", "metadata": None},
                            {"id": "t2", "type": "deposit", "status": "success", "amount": "1200.00", "currency": "USDT", "createdAt": "2026-11-03T12:00:00Z", "updatedAt": "2026-11-03T12:00:01Z", "metadata": None},
                            {"id": "t3", "type": "transfer", "status": "success", "amount": "640000.00", "currency": "ARGt", "createdAt": "2026-11-05T12:00:00Z", "updatedAt": "2026-11-05T12:00:01Z", "metadata": None},
                        ]
                    }
                raise AssertionError(f"Tool inesperado: {name}")

            with tempfile.TemporaryDirectory() as tmp:
                client = _make_mock_router_client(router, Path(tmp) / "t.json")
                try:
                    bridge = BeloRamasBridge(BeloTools(client))
                    acc = await bridge.get_account(belotag="@usuario")
                    self.assertEqual(acc.pesos, 1000.0)
                    self.assertEqual(acc.dolares, 871.0)
                    self.assertEqual(acc.rendimiento, 415.0)
                    self.assertEqual(acc.rate, 1280.0)
                    self.assertEqual(acc.belotag, "@usuario")

                    prof = await bridge.get_profile()
                    self.assertEqual(prof.income, 1200.0)
                    self.assertEqual(prof.income_every, "una vez por mes")
                    self.assertEqual(prof.spend, 500.0)
                finally:
                    await client.close()

        asyncio.run(run())

    def test_execute_approved_swap_aborts_on_rate_drift_and_polls_success(self):
        async def run():
            confirm_called = []

            def router_drift(name, args):
                if name == "belo_preview_swap":
                    return {"id": "q-1", "status": "quoted", "pairCode": "USDT/ARGt", "type": "BUY", "price": "1320.00", "baseAmount": "360.00", "quoteAmount": "475200.00", "expiresAt": "2026-11-28T10:00:00Z"}
                if name == "belo_confirm_swap":
                    confirm_called.append(args)
                raise AssertionError(f"No debía llamarse a {name}")

            with tempfile.TemporaryDirectory() as tmp:
                c1 = _make_mock_router_client(router_drift, Path(tmp) / "t1.json")
                try:
                    bridge1 = BeloRamasBridge(BeloTools(c1))
                    res_abort = await bridge1.execute_approved_swap(
                        pair_code="USDT/ARGt",
                        quote_amount="360.00",
                        quote_currency="USDT",
                        swap_type="BUY",
                        expected_rate="1280.00",
                    )
                    self.assertEqual(res_abort.status, "cancelled_rate_changed")
                    self.assertEqual(confirm_called, [])
                finally:
                    await c1.close()

            poll_count = {"n": 0}

            def router_ok(name, args):
                if name == "belo_preview_swap":
                    return {"id": "q-2", "status": "quoted", "pairCode": "USDT/ARGt", "type": "BUY", "price": "1285.00", "baseAmount": "360.00", "quoteAmount": "462600.00", "expiresAt": "2026-11-28T10:00:00Z"}
                if name == "belo_confirm_swap":
                    return {"id": "q-2", "status": "pending", "approvalExpiresAt": None}
                if name == "belo_get_transaction":
                    poll_count["n"] += 1
                    status = "pending" if poll_count["n"] == 1 else "success"
                    return {"id": "q-2", "type": "swap", "status": status, "amount": "360.00", "currency": "USDT", "createdAt": "2026-11-28T00:00:00Z", "updatedAt": "2026-11-28T00:00:02Z", "metadata": None}
                raise AssertionError(f"Tool inesperado: {name}")

            with tempfile.TemporaryDirectory() as tmp:
                c2 = _make_mock_router_client(router_ok, Path(tmp) / "t2.json")
                try:
                    bridge2 = BeloRamasBridge(BeloTools(c2))
                    res_ok = await bridge2.execute_approved_swap(
                        pair_code="USDT/ARGt",
                        quote_amount="360.00",
                        quote_currency="USDT",
                        swap_type="BUY",
                        expected_rate="1280.00",
                        poll_interval=0.0,
                        max_polls=5,
                    )
                    self.assertEqual(res_ok.status, "executed")
                    self.assertEqual(res_ok.transaction.status, "success")
                    self.assertEqual(poll_count["n"], 2)
                finally:
                    await c2.close()

        asyncio.run(run())


# ─── 4. Test en vivo opcional contra belo MCP ─────────────────────

@unittest.skipUnless(
    os.environ.get("BELO_LIVE_TEST") == "1" and TOKEN_FILE.exists(),
    "Requiere BELO_LIVE_TEST=1 y tokens guardados en ~/.belo_mcp_tokens.json",
)
class TestBeloLiveMCP(unittest.TestCase):
    def test_live_read_only_and_safe_preview(self):
        async def run():
            async with BeloMCPClient() as client:
                tools = BeloTools(client)

                balances = await tools.get_balances()
                self.assertGreater(len(balances), 0)
                for b in balances:
                    self.assertTrue(b.currency)
                    self.assertIsInstance(b.available, str)

                txs = await tools.list_transactions(limit=5)
                self.assertIsInstance(txs, list)

                vaults = await tools.list_vaults()
                self.assertIsInstance(vaults, list)
                if vaults:
                    detail = await tools.get_vault(vaults[0].id)
                    self.assertEqual(detail.id, vaults[0].id)

                bridge = BeloRamasBridge(tools)
                acc = await bridge.get_account(rate_override="1280")
                prof = await bridge.get_profile(rate_override="1280")
                self.assertEqual(acc.mode, "belo")
                self.assertGreater(acc.rate, 0)
                self.assertIsInstance(prof.income, float)

                try:
                    quote = await tools.preview_swap("USDT/ARGt", "1.00", "USDT", "BUY")
                    self.assertTrue(quote.id)
                except BeloToolError as exc:
                    # En cuentas con saldo 0, belo rechaza la cotización sin mover fondos
                    self.assertIn("Insufficient balance", str(exc))

        asyncio.run(run())


if __name__ == "__main__":
    unittest.main()
