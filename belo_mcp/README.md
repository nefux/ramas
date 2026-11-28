# `belo_mcp` — Cliente MCP y Puente para Ramas

Módulo Python independiente para conectar el backend de **Ramas** (`FastAPI`) con **belo** a través de su servidor MCP oficial (`https://b2b.belo.app/mcp`).

> **Alcance:** este paquete contiene únicamente la capa de conexión con belo (OAuth2 + PKCE, herramientas MCP tipadas y adaptador al formato de Ramas). No toca rutas FastAPI, Supabase ni `app/`.

---

## 1. Qué incluye cada archivo

| Archivo | Qué hace |
|---|---|
| `client.py` | `BeloMCPClient`: descubrimiento OAuth en `bifrost.belo.app`, registro dinámico de cliente, flujo Authorization Code + PKCE con callback local, guardado/refresh de tokens (`~/.belo_mcp_tokens.json`), JSON-RPC 2.0 sobre Streamable HTTP / SSE y manejo de errores (`BeloToolError`). |
| `tools.py` | `BeloTools`: wrapper tipado para los **7 tools principales** de belo (`get_balances`, `list_transactions`, `preview_swap`, `confirm_swap`, `get_transaction`, `list_vaults`, `get_vault`). Mantiene montos como `str` decimal (nunca `float`). |
| `bridge.py` | `BeloRamasBridge`: adapta las respuestas de belo al contrato de [`docs/api.md`](../docs/api.md) (`RamasAccount`, `RamasProfile`) y ejecuta swaps aprobados verificando que la cotización no haya cambiado más de `1 %` antes de confirmar + polling hasta estado terminal. |
| `example.py` | Script de verificación en vivo (solo lectura + un `preview_swap`, nunca mueve fondos). |
| `test_belo_mcp.py` | Tests unitarios offline (con mocks HTTP) + test opcional en vivo contra belo (`BELO_LIVE_TEST=1`). |
| `requirements.txt` | Dependencia mínima (`httpx>=0.27.0`). |

---

## 2. Cómo lo importa el backend (FastAPI)

### Instalación
```bash
pip install -r belo_mcp/requirements.txt
```

### A) Conectar una vez y leer cuenta / perfil (`GET /api/account`, `GET /api/profile`)
```python
from belo_mcp import BeloMCPClient, BeloRamasBridge, BeloTools

client = BeloMCPClient()
await client.connect()  # la 1ra vez abre OAuth en navegador; luego reutiliza y refresca tokens

bridge = BeloRamasBridge(BeloTools(client))

account = await bridge.get_account(belotag="@usuario")
# account.to_dict() -> {"pesos": ..., "dolares": ..., "rendimiento": ..., "rate": ..., "mode": "belo", "belotag": "@usuario"}

profile = await bridge.get_profile()
# profile.to_dict() -> {"income": ..., "income_every": ..., "spend": ..., "rate": ...}
```

### B) Usar los 7 tools de belo directamente
```python
tools = BeloTools(client)

balances = await tools.get_balances()          # ARGt (pesos), USDT, USDC, BTC, etc.
txs = await tools.list_transactions(limit=20)
vaults = await tools.list_vaults()             # Read-only en belo MCP
quote = await tools.preview_swap(              # Paso 1 (seguro, no mueve plata)
    pair_code="USDT/ARGt",
    quote_amount="100.00",
    quote_currency="USDT",
    swap_type="BUY",
)
```

### C) Ejecutar un swap al aprobar una propuesta (`POST /api/proposals/{id}/approve`)
```python
res = await bridge.execute_approved_swap(
    pair_code="USDT/ARGt",
    quote_amount="360.00",
    quote_currency="USDT",
    swap_type="BUY",
    expected_rate="1280.00",
)
# Si el precio cambió > 1 %: res.status == "cancelled_rate_changed" (no llama a confirm_swap)
# Si está dentro del 1 %: confirma en belo y pollea get_transaction hasta "success" / "failed"
```

---

## 3. Reglas importantes de belo MCP ya contempladas

1. **Pesos argentinos = `ARGt`** (no `ARS` en balances spot/pares de swap).
2. **Montos siempre como string decimal** en llamadas y respuestas de `BeloTools` (en `BeloRamasBridge` se usa `Decimal` internamente y solo se redondea a JSON al armar `RamasAccount` / `RamasProfile`).
3. **Flujo en dos pasos:** `preview_swap` cotiza sin mover fondos; `confirm_swap` es irreversible y puede quedar en `awaiting_approval` hasta que la persona apruebe en la app de belo.
4. **Bóvedas (`vaults`) son solo lectura** desde este servidor MCP (no permite mover fondos hacia/desde vaults).

---

## 4. Credenciales (qué NO se sube al repo)

- **Nunca se guardan tokens en Git.** Al autorizar por OAuth2, `BeloMCPClient` guarda los tokens fuera del repositorio en `~/.belo_mcp_tokens.json` (y `belo_mcp/.gitignore` bloquea `.env`, `__pycache__/` y `*tokens*.json`).

---

## 5. Cómo probarlo en local (sin mover dinero real)

Desde la raíz del repositorio:

1. **Tests unitarios offline (`$0`, sin login):**
   ```bash
   python -m pytest belo_mcp/test_belo_mcp.py -v
   ```
2. **Prueba interactiva real contra `https://b2b.belo.app/mcp` (solo lectura + preview seguro):**
   ```bash
   python -m belo_mcp.example
   ```
   *(La primera vez abre el navegador en `bifrost.belo.app` para autorizar tu cuenta).*
3. **Suite incluyendo test en vivo (con `~/.belo_mcp_tokens.json` ya creado):**
   ```bash
   BELO_LIVE_TEST=1 python -m pytest belo_mcp/test_belo_mcp.py -v
   ```
