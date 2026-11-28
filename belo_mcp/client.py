"""
BeloMCPClient — Conexión OAuth2+PKCE con el MCP de belo.

Maneja:
- Descubrimiento OAuth (.well-known)
- Registro dinámico de cliente
- Flujo Authorization Code + PKCE
- Persistencia de tokens en disco
- Refresh automático de tokens
- Llamadas JSON-RPC 2.0 al MCP
"""

import asyncio
import base64
import hashlib
import json
import secrets
import time
import webbrowser
from dataclasses import dataclass, field
from http.server import HTTPServer, BaseHTTPRequestHandler
from pathlib import Path
from typing import Any, Optional
from urllib.parse import urlencode, urlparse, parse_qs

import httpx


class BeloToolError(RuntimeError):
    """Error devuelto por un tool de belo MCP (isError=true)."""


# ─── Configuración ───────────────────────────────────────────────

MCP_URL = "https://b2b.belo.app/mcp"
OAUTH_DISCOVERY = "https://bifrost.belo.app/.well-known/oauth-authorization-server"
TOKEN_FILE = Path.home() / ".belo_mcp_tokens.json"
CALLBACK_PORT = 19284  # Puerto local para capturar el callback OAuth
REDIRECT_URI = f"http://127.0.0.1:{CALLBACK_PORT}/callback"


# ─── Helper: Servidor local para capturar OAuth callback ─────────

class _CallbackHandler(BaseHTTPRequestHandler):
    """Captura el ?code= del redirect OAuth."""

    code: Optional[str] = None
    error: Optional[str] = None

    def do_GET(self):
        parsed = urlparse(self.path)
        if parsed.path == "/favicon.ico":
            self.send_response(204)
            self.end_headers()
            return

        params = parse_qs(parsed.query)

        if "code" in params:
            _CallbackHandler.code = params["code"][0]
            body = b"<html><body><h2>Autorizado! Podes cerrar esta ventana.</h2></body></html>"
            self.send_response(200)
        elif "error" in params:
            _CallbackHandler.error = params.get("error_description", params["error"])[0]
            body = f"<html><body><h2>Error: {_CallbackHandler.error}</h2></body></html>".encode()
            self.send_response(400)
        else:
            body = b"<html><body><h2>Respuesta inesperada</h2></body></html>"
            self.send_response(400)

        self.send_header("Content-Type", "text/html")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, format, *args):
        pass  # Silenciar logs del servidor


def _wait_for_callback(timeout: int = 120) -> str:
    """Levanta un servidor HTTP local y espera el callback OAuth."""
    _CallbackHandler.code = None
    _CallbackHandler.error = None

    server = HTTPServer(("127.0.0.1", CALLBACK_PORT), _CallbackHandler)
    deadline = time.monotonic() + timeout

    # Atender requests hasta recibir el code o vencer el timeout
    while _CallbackHandler.code is None and _CallbackHandler.error is None:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            break
        server.timeout = min(remaining, 2.0)
        server.handle_request()

    server.server_close()

    if _CallbackHandler.error:
        raise RuntimeError(f"OAuth error: {_CallbackHandler.error}")
    if _CallbackHandler.code is None:
        raise TimeoutError("No se recibió el código OAuth a tiempo")

    return _CallbackHandler.code


# ─── PKCE helpers ────────────────────────────────────────────────

def _generate_code_verifier() -> str:
    return secrets.token_urlsafe(64)[:128]


def _generate_code_challenge(verifier: str) -> str:
    digest = hashlib.sha256(verifier.encode("ascii")).digest()
    return base64.urlsafe_b64encode(digest).rstrip(b"=").decode("ascii")


# ─── Cliente principal ───────────────────────────────────────────

@dataclass
class BeloMCPClient:
    """
    Cliente MCP para belo.

    Maneja OAuth2 + PKCE automáticamente y expone call_tool()
    para invocar cualquier tool del MCP de belo.
    """

    mcp_url: str = MCP_URL
    token_file: Path = TOKEN_FILE
    rate_limit_retries: int = 2
    rate_limit_backoff_seconds: float = 1.5
    _http: Optional[httpx.AsyncClient] = field(default=None, repr=False)
    _access_token: Optional[str] = field(default=None, repr=False)
    _refresh_token: Optional[str] = field(default=None, repr=False)
    _client_id: Optional[str] = field(default=None, repr=False)
    _token_endpoint: Optional[str] = field(default=None, repr=False)
    _rpc_id: int = field(default=0, repr=False)
    _mcp_session_id: Optional[str] = field(default=None, repr=False)

    # ── Conexión ─────────────────────────────────────────────

    async def connect(self):
        """
        Conecta con belo MCP.
        Si hay tokens guardados los usa; si no, abre el navegador para OAuth.
        """
        self._http = httpx.AsyncClient(timeout=30.0)

        # Intentar cargar tokens guardados
        if self._load_tokens():
            # Verificar si el token funciona con un initialize
            try:
                await self._mcp_initialize()
                print("✅ Conectado con tokens guardados")
                return
            except Exception:
                print("⚠️  Tokens expirados, re-autenticando...")

        # Flujo OAuth completo
        await self._oauth_flow()
        await self._mcp_initialize()
        print("✅ Conectado con belo MCP")

    async def close(self):
        """Cierra la conexión HTTP."""
        if self._http:
            await self._http.aclose()
            self._http = None

    # ── OAuth2 + PKCE ────────────────────────────────────────

    async def _oauth_flow(self):
        """Ejecuta el flujo OAuth2 completo con PKCE."""

        # 1. Descubrir endpoints OAuth
        print("🔍 Descubriendo endpoints OAuth...")
        resp = await self._http.get(OAUTH_DISCOVERY)
        resp.raise_for_status()
        discovery = resp.json()

        authorization_endpoint = discovery["authorization_endpoint"]
        self._token_endpoint = discovery["token_endpoint"]
        registration_endpoint = discovery.get("registration_endpoint")

        # 2. Registro dinámico de cliente (si hay endpoint)
        if registration_endpoint:
            print("📝 Registrando cliente dinámico...")
            reg_resp = await self._http.post(
                registration_endpoint,
                json={
                    "client_name": "Ramas belo MCP Client",
                    "redirect_uris": [REDIRECT_URI],
                    "grant_types": ["authorization_code", "refresh_token"],
                    "response_types": ["code"],
                    "token_endpoint_auth_method": "none",
                },
            )
            reg_resp.raise_for_status()
            reg_data = reg_resp.json()
            self._client_id = reg_data["client_id"]
        else:
            raise RuntimeError("El servidor OAuth no soporta registro dinámico")

        # 3. Generar PKCE
        code_verifier = _generate_code_verifier()
        code_challenge = _generate_code_challenge(code_verifier)

        # 4. Construir URL de autorización
        auth_params = urlencode({
            "response_type": "code",
            "client_id": self._client_id,
            "redirect_uri": REDIRECT_URI,
            "code_challenge": code_challenge,
            "code_challenge_method": "S256",
        })
        auth_url = f"{authorization_endpoint}?{auth_params}"

        # 5. Abrir navegador y esperar callback
        print(f"🌐 Abriendo navegador para autorización...")
        print(f"   Si no se abre, andá a: {auth_url}")
        webbrowser.open(auth_url)

        # Esperar el callback en un thread separado para no bloquear
        loop = asyncio.get_event_loop()
        code = await loop.run_in_executor(None, _wait_for_callback)

        # 6. Intercambiar code por tokens
        print("🔑 Intercambiando código por tokens...")
        token_resp = await self._http.post(
            self._token_endpoint,
            data={
                "grant_type": "authorization_code",
                "code": code,
                "redirect_uri": REDIRECT_URI,
                "client_id": self._client_id,
                "code_verifier": code_verifier,
            },
        )
        token_resp.raise_for_status()
        token_data = token_resp.json()

        self._access_token = token_data["access_token"]
        self._refresh_token = token_data.get("refresh_token")

        self._save_tokens()
        print("💾 Tokens guardados")

    async def _refresh_access_token(self):
        """Renueva el access_token usando el refresh_token."""
        if not self._refresh_token or not self._token_endpoint:
            raise RuntimeError("No hay refresh_token. Ejecutá connect() de nuevo.")

        resp = await self._http.post(
            self._token_endpoint,
            data={
                "grant_type": "refresh_token",
                "refresh_token": self._refresh_token,
                "client_id": self._client_id,
            },
        )

        if resp.status_code != 200:
            # Refresh falló — hay que re-autenticar
            print("⚠️  Refresh falló, necesitás re-autorizar")
            await self._oauth_flow()
            return

        token_data = resp.json()
        self._access_token = token_data["access_token"]
        if "refresh_token" in token_data:
            self._refresh_token = token_data["refresh_token"]

        self._save_tokens()

    # ── MCP Protocol ─────────────────────────────────────────

    async def _mcp_initialize(self):
        """Envía el handshake MCP initialize."""
        result = await self._mcp_request("initialize", {
            "protocolVersion": "2025-11-25",
            "capabilities": {},
            "clientInfo": {"name": "ramas-belo-client", "version": "0.1.0"},
        })
        # Enviar initialized notification
        await self._mcp_notify("notifications/initialized", {})
        return result

    async def _mcp_request(self, method: str, params: dict) -> dict:
        """Envía un request JSON-RPC 2.0 al MCP."""
        self._rpc_id += 1

        headers = {
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
            "Authorization": f"Bearer {self._access_token}",
        }
        if self._mcp_session_id:
            headers["Mcp-Session-Id"] = self._mcp_session_id

        payload = {
            "jsonrpc": "2.0",
            "id": self._rpc_id,
            "method": method,
            "params": params,
        }

        resp = await self._http.post(self.mcp_url, json=payload, headers=headers)

        if resp.status_code == 401:
            # Token expirado — refrescar y reintentar
            await self._refresh_access_token()
            headers["Authorization"] = f"Bearer {self._access_token}"
            resp = await self._http.post(self.mcp_url, json=payload, headers=headers)

        # Guardar session ID del MCP
        if "mcp-session-id" in resp.headers:
            self._mcp_session_id = resp.headers["mcp-session-id"]

        resp.raise_for_status()

        # Parsear respuesta — puede ser JSON directo o SSE
        content_type = resp.headers.get("content-type", "")

        if "text/event-stream" in content_type:
            return self._parse_sse(resp.text)
        else:
            data = resp.json()
            if "error" in data:
                error = data["error"]
                raise RuntimeError(f"MCP error {error.get('code')}: {error.get('message')}")
            return data.get("result", data)

    async def _mcp_notify(self, method: str, params: dict):
        """Envía una notification JSON-RPC (sin esperar respuesta)."""
        headers = {
            "Content-Type": "application/json",
            "Authorization": f"Bearer {self._access_token}",
        }
        if self._mcp_session_id:
            headers["Mcp-Session-Id"] = self._mcp_session_id

        payload = {
            "jsonrpc": "2.0",
            "method": method,
            "params": params,
        }

        await self._http.post(self.mcp_url, json=payload, headers=headers)

    def _parse_sse(self, text: str) -> dict:
        """Parsea Server-Sent Events y extrae el resultado JSON-RPC."""
        for line in text.splitlines():
            if line.startswith("data: "):
                raw_json = line[6:].strip()
                if not raw_json:
                    continue
                data = json.loads(raw_json)
                if "result" in data:
                    return data["result"]
                if "error" in data:
                    error = data["error"]
                    raise RuntimeError(
                        f"MCP error {error.get('code')}: {error.get('message')}"
                    )
        raise RuntimeError("No se encontró resultado en la respuesta SSE")

    # ── Tool calls ───────────────────────────────────────────

    async def call_tool(self, name: str, arguments: Optional[dict] = None) -> Any:
        """
        Llama un tool del MCP de belo.

        Args:
            name: Nombre del tool (ej: "belo_get_balances")
            arguments: Parámetros del tool (dict o None)

        Returns:
            El contenido de la respuesta del tool
        """
        params = {"name": name}
        if arguments:
            params["arguments"] = arguments

        for attempt in range(self.rate_limit_retries + 1):
            result = await self._mcp_request("tools/call", params)
            content = result.get("content", [])

            if result.get("isError"):
                texts = [
                    item.get("text", "")
                    for item in content
                    if item.get("type") == "text"
                ]
                msg = "\n".join(texts) or f"Error ejecutando {name}"
                is_rate_limit = "rate_limited" in msg or "Too many requests" in msg
                if is_rate_limit and attempt < self.rate_limit_retries:
                    await asyncio.sleep(self.rate_limit_backoff_seconds * (attempt + 1))
                    continue
                raise BeloToolError(msg)

            if "structuredContent" in result and result["structuredContent"] is not None:
                return result["structuredContent"]

            if not content:
                return None

            # Buscar el primer texto y parsearlo como JSON
            for item in content:
                if item.get("type") == "text":
                    try:
                        return json.loads(item["text"])
                    except (json.JSONDecodeError, TypeError):
                        return item["text"]

            return content

        raise BeloToolError(f"Error ejecutando {name}")

    # ── Persistencia de tokens ───────────────────────────────

    def _save_tokens(self):
        """Guarda tokens en disco."""
        data = {
            "access_token": self._access_token,
            "refresh_token": self._refresh_token,
            "client_id": self._client_id,
            "token_endpoint": self._token_endpoint,
        }
        self.token_file.write_text(json.dumps(data, indent=2))

    def _load_tokens(self) -> bool:
        """Carga tokens de disco. Retorna True si se cargaron."""
        if not self.token_file.exists():
            return False

        try:
            data = json.loads(self.token_file.read_text())
            self._access_token = data.get("access_token")
            self._refresh_token = data.get("refresh_token")
            self._client_id = data.get("client_id")
            self._token_endpoint = data.get("token_endpoint")
            return bool(self._access_token)
        except (json.JSONDecodeError, KeyError):
            return False

    # ── Context manager ──────────────────────────────────────

    async def __aenter__(self):
        await self.connect()
        return self

    async def __aexit__(self, *exc):
        await self.close()
