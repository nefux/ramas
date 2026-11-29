"""
BeloMCPClient — Conexión OAuth2+PKCE con el MCP de belo.

Soporta:
- Modo CLI interactivo (abre navegador y levanta callback en 127.0.0.1)
- Modo servidor / serverless headless (tokens desde dict/DB, variables de entorno
  BELO_* o archivo local, con flujo OAuth web start/finish y refresh automático)
- Llamadas JSON-RPC 2.0 sobre Streamable HTTP / SSE con retry en rate_limited
"""

from __future__ import annotations

import asyncio
import base64
import hashlib
import inspect
import json
import os
import secrets
import time
import webbrowser
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from typing import Any, Callable, Optional
from urllib.parse import parse_qs, urlencode, urlparse

import httpx


class BeloToolError(RuntimeError):
    """Error devuelto por un tool de belo MCP (isError=true)."""


class BeloAuthRequiredError(RuntimeError):
    """No hay tokens válidos para conectar con belo MCP en modo headless."""


# ─── Configuración ───────────────────────────────────────────────

MCP_URL = "https://b2b.belo.app/mcp"
OAUTH_DISCOVERY = "https://bifrost.belo.app/.well-known/oauth-authorization-server"
TOKEN_FILE = Path.home() / ".belo_mcp_tokens.json"
CALLBACK_PORT = 19284
REDIRECT_URI = f"http://127.0.0.1:{CALLBACK_PORT}/callback"


# ─── Helper: Servidor local para capturar OAuth callback (CLI) ───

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
        pass


def _wait_for_callback(timeout: int = 120) -> str:
    """Levanta un servidor HTTP local y espera el callback OAuth."""
    _CallbackHandler.code = None
    _CallbackHandler.error = None

    server = HTTPServer(("127.0.0.1", CALLBACK_PORT), _CallbackHandler)
    deadline = time.monotonic() + timeout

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

    Soporta tokens inyectados (dict/DB), variables de entorno BELO_*,
    archivo local (~/.belo_mcp_tokens.json) y flujo interactivo o web OAuth2+PKCE.
    """

    mcp_url: str = MCP_URL
    oauth_discovery_url: str = OAUTH_DISCOVERY
    token_file: Optional[Path] = TOKEN_FILE
    tokens: Optional[dict[str, Any]] = field(default=None, repr=False)
    headless: bool = False
    allow_env_tokens: bool = True
    on_tokens_updated: Optional[Callable[[dict[str, Any]], Any]] = field(default=None, repr=False)
    transport: Optional[httpx.AsyncBaseTransport] = field(default=None, repr=False)
    rate_limit_retries: int = 2
    rate_limit_backoff_seconds: float = 1.5
    _http: Optional[httpx.AsyncClient] = field(default=None, repr=False)
    _access_token: Optional[str] = field(default=None, repr=False)
    _refresh_token: Optional[str] = field(default=None, repr=False)
    _client_id: Optional[str] = field(default=None, repr=False)
    _token_endpoint: Optional[str] = field(default=None, repr=False)
    _rpc_id: int = field(default=0, repr=False)
    _mcp_session_id: Optional[str] = field(default=None, repr=False)

    def _ensure_http(self) -> httpx.AsyncClient:
        if self._http is None:
            self._http = httpx.AsyncClient(timeout=30.0, transport=self.transport)
        return self._http

    def export_tokens(self) -> dict[str, Any]:
        """Devuelve un dict serializable con los tokens actuales (sin incluir None)."""
        return {
            "access_token": self._access_token,
            "refresh_token": self._refresh_token,
            "client_id": self._client_id,
            "token_endpoint": self._token_endpoint,
        }

    # ── Conexión ─────────────────────────────────────────────

    async def connect(self):
        """
        Conecta con belo MCP.
        Prioridad de tokens: dict inyectado -> env BELO_* -> token_file.
        En headless=False, abre navegador si no hay tokens válidos.
        """
        self._ensure_http()

        if self._load_tokens():
            if not self._access_token and self._refresh_token:
                await self._refresh_access_token()
            try:
                await self._mcp_initialize()
                if not self.headless:
                    print("✅ Conectado con tokens guardados")
                return
            except BeloAuthRequiredError:
                raise
            except Exception as exc:
                if self.headless:
                    raise BeloAuthRequiredError(
                        "La sesión de belo expiró y necesita volver a autorizarse."
                    ) from exc
                print("⚠️  Tokens expirados, re-autenticando...")

        if self.headless:
            raise BeloAuthRequiredError(
                "No hay tokens configurados para conectar con belo MCP."
            )

        await self._oauth_flow()
        await self._mcp_initialize()
        print("✅ Conectado con belo MCP")

    async def close(self):
        """Cierra la conexión HTTP."""
        if self._http:
            await self._http.aclose()
            self._http = None

    # ── OAuth2 + PKCE (Web e Interactivo) ────────────────────

    async def start_web_oauth(
        self,
        redirect_uri: str,
        client_name: str = "Ramas belo MCP Client",
    ) -> dict[str, str]:
        """
        Prepara una URL de autorización OAuth2 + PKCE para backend web (sin abrir browser).
        Retorna auth_url, state, code_verifier, client_id y token_endpoint.
        """
        http = self._ensure_http()
        resp = await http.get(self.oauth_discovery_url)
        resp.raise_for_status()
        discovery = resp.json()

        authorization_endpoint = discovery["authorization_endpoint"]
        token_endpoint = discovery["token_endpoint"]
        registration_endpoint = discovery.get("registration_endpoint")
        if not registration_endpoint:
            raise RuntimeError("El servidor OAuth no soporta registro dinámico")

        reg_payload = {
            "client_name": client_name,
            "redirect_uris": [redirect_uri],
            "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"],
            "token_endpoint_auth_method": "none",
        }
        print(f"[belo-oauth] Registrando cliente con redirect_uri={redirect_uri}")
        reg_resp = await http.post(registration_endpoint, json=reg_payload)
        if reg_resp.status_code != 200 and reg_resp.status_code != 201:
            body_text = reg_resp.text[:500] if reg_resp.text else "(vacío)"
            print(
                f"[belo-oauth] ERROR en registro dinámico: "
                f"status={reg_resp.status_code} body={body_text} "
                f"redirect_uri={redirect_uri}"
            )
            reg_resp.raise_for_status()
        client_id = reg_resp.json()["client_id"]

        code_verifier = _generate_code_verifier()
        code_challenge = _generate_code_challenge(code_verifier)
        state = secrets.token_urlsafe(24)

        auth_params = urlencode({
            "response_type": "code",
            "client_id": client_id,
            "redirect_uri": redirect_uri,
            "code_challenge": code_challenge,
            "code_challenge_method": "S256",
            "state": state,
        })
        return {
            "auth_url": f"{authorization_endpoint}?{auth_params}",
            "state": state,
            "code_verifier": code_verifier,
            "client_id": client_id,
            "token_endpoint": token_endpoint,
        }

    async def finish_web_oauth(
        self,
        *,
        code: str,
        redirect_uri: str,
        client_id: str,
        code_verifier: str,
        token_endpoint: str,
    ) -> dict[str, Any]:
        """Intercambia el code OAuth web por tokens y actualiza el cliente."""
        http = self._ensure_http()
        token_resp = await http.post(
            token_endpoint,
            data={
                "grant_type": "authorization_code",
                "code": code,
                "redirect_uri": redirect_uri,
                "client_id": client_id,
                "code_verifier": code_verifier,
            },
        )
        token_resp.raise_for_status()
        token_data = token_resp.json()

        self._access_token = token_data["access_token"]
        self._refresh_token = token_data.get("refresh_token")
        self._client_id = client_id
        self._token_endpoint = token_endpoint

        await self._persist_tokens()
        return self.export_tokens()

    async def _oauth_flow(self):
        """Ejecuta el flujo OAuth2 interactivo con servidor callback local."""
        print("🔍 Descubriendo endpoints OAuth...")
        print("📝 Registrando cliente dinámico...")
        setup = await self.start_web_oauth(REDIRECT_URI)
        auth_url = setup["auth_url"]

        print("🌐 Abriendo navegador para autorización...")
        print(f"   Si no se abre, andá a: {auth_url}")
        webbrowser.open(auth_url)

        loop = asyncio.get_event_loop()
        code = await loop.run_in_executor(None, _wait_for_callback)

        print("🔑 Intercambiando código por tokens...")
        await self.finish_web_oauth(
            code=code,
            redirect_uri=REDIRECT_URI,
            client_id=setup["client_id"],
            code_verifier=setup["code_verifier"],
            token_endpoint=setup["token_endpoint"],
        )
        print("💾 Tokens guardados")

    async def _refresh_access_token(self):
        """Renueva el access_token usando el refresh_token."""
        if not self._refresh_token or not self._token_endpoint:
            if self.headless:
                raise BeloAuthRequiredError("No hay refresh_token de belo disponible.")
            raise RuntimeError("No hay refresh_token. Ejecutá connect() de nuevo.")

        http = self._ensure_http()
        resp = await http.post(
            self._token_endpoint,
            data={
                "grant_type": "refresh_token",
                "refresh_token": self._refresh_token,
                "client_id": self._client_id,
            },
        )

        if resp.status_code != 200:
            if self.headless:
                raise BeloAuthRequiredError(
                    "No se pudo renovar la autorización con belo. Volvé a autorizar."
                )
            print("⚠️  Refresh falló, necesitás re-autorizar")
            await self._oauth_flow()
            return

        token_data = resp.json()
        self._access_token = token_data["access_token"]
        if "refresh_token" in token_data:
            self._refresh_token = token_data["refresh_token"]

        await self._persist_tokens()

    # ── MCP Protocol ─────────────────────────────────────────

    async def _mcp_initialize(self):
        """Envía el handshake MCP initialize."""
        result = await self._mcp_request("initialize", {
            "protocolVersion": "2025-11-25",
            "capabilities": {},
            "clientInfo": {"name": "ramas-belo-client", "version": "0.1.0"},
        })
        await self._mcp_notify("notifications/initialized", {})
        return result

    async def _mcp_request(self, method: str, params: dict) -> dict:
        """Envía un request JSON-RPC 2.0 al MCP."""
        self._rpc_id += 1
        http = self._ensure_http()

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

        resp = await http.post(self.mcp_url, json=payload, headers=headers)

        if resp.status_code == 401:
            await self._refresh_access_token()
            headers["Authorization"] = f"Bearer {self._access_token}"
            resp = await http.post(self.mcp_url, json=payload, headers=headers)

        if "mcp-session-id" in resp.headers:
            self._mcp_session_id = resp.headers["mcp-session-id"]

        resp.raise_for_status()

        content_type = resp.headers.get("content-type", "")
        if "text/event-stream" in content_type:
            return self._parse_sse(resp.text)

        data = resp.json()
        if "error" in data:
            error = data["error"]
            raise RuntimeError(f"MCP error {error.get('code')}: {error.get('message')}")
        return data.get("result", data)

    async def _mcp_notify(self, method: str, params: dict):
        """Envía una notification JSON-RPC (sin esperar respuesta)."""
        http = self._ensure_http()
        headers = {
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
            "Authorization": f"Bearer {self._access_token}",
        }
        if self._mcp_session_id:
            headers["Mcp-Session-Id"] = self._mcp_session_id

        payload = {
            "jsonrpc": "2.0",
            "method": method,
            "params": params,
        }

        await http.post(self.mcp_url, json=payload, headers=headers)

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
        params: dict[str, Any] = {"name": name}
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
        """Guarda tokens en disco cuando existe token_file escribible."""
        if self.token_file is None:
            return
        try:
            self.token_file.write_text(json.dumps(self.export_tokens(), indent=2))
        except OSError:
            pass

    async def _persist_tokens(self):
        data = self.export_tokens()
        if self.on_tokens_updated is not None:
            res = self.on_tokens_updated(data)
            if inspect.isawaitable(res):
                await res
        if not self.headless or self.on_tokens_updated is None:
            self._save_tokens()

    def _apply_token_dict(self, data: dict[str, Any]) -> bool:
        self._access_token = data.get("access_token") or None
        self._refresh_token = data.get("refresh_token") or None
        self._client_id = data.get("client_id") or None
        self._token_endpoint = data.get("token_endpoint") or (
            "https://bifrost.belo.app/oauth/token" if self._refresh_token else None
        )
        return bool(self._access_token or self._refresh_token)

    def _load_tokens(self) -> bool:
        """Carga tokens desde dict inyectado, env BELO_* o archivo local."""
        if self.tokens and self._apply_token_dict(self.tokens):
            return True

        if self.allow_env_tokens:
            env_data = {
                "access_token": os.getenv("BELO_ACCESS_TOKEN", "").strip(),
                "refresh_token": os.getenv("BELO_REFRESH_TOKEN", "").strip(),
                "client_id": os.getenv("BELO_CLIENT_ID", "").strip(),
                "token_endpoint": os.getenv(
                    "BELO_TOKEN_ENDPOINT", "https://bifrost.belo.app/oauth/token"
                ).strip(),
            }
            if env_data["access_token"] or env_data["refresh_token"]:
                return self._apply_token_dict(env_data)

        if self.token_file is not None and self.token_file.exists():
            try:
                data = json.loads(self.token_file.read_text())
                return self._apply_token_dict(data)
            except (json.JSONDecodeError, KeyError, OSError):
                return False

        return False

    # ── Context manager ──────────────────────────────────────

    async def __aenter__(self):
        await self.connect()
        return self

    async def __aexit__(self, *exc):
        await self.close()
