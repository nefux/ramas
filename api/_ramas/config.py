from __future__ import annotations

import os
from dataclasses import dataclass, field
from functools import lru_cache

try:
    from dotenv import load_dotenv

    load_dotenv()
except ImportError:  # pragma: no cover
    pass


def _split_csv(value: str | None) -> list[str]:
    if not value:
        return ["*"]
    return [item.strip() for item in value.split(",") if item.strip()]


def _parse_bool(value: str | None, default: bool) -> bool:
    if value is None or not value.strip():
        return default
    return value.strip().lower() in {"1", "true", "yes", "si", "on"}


@dataclass(frozen=True)
class Settings:
    app_version: str = "0.1.0"
    app_mode: str = "demo"
    supabase_url: str = ""
    supabase_service_role_key: str = ""
    supabase_jwt_secret: str = ""
    deepseek_api_key: str = ""
    deepseek_base_url: str = "https://api.deepseek.com"
    deepseek_model: str = "deepseek-chat"
    deepseek_timeout_seconds: float = 12.0
    cors_origins: list[str] = field(default_factory=lambda: ["*"])
    belo_mcp_url: str = "https://b2b.belo.app/mcp"
    belo_oauth_discovery_url: str = "https://bifrost.belo.app/.well-known/oauth-authorization-server"
    belo_access_token: str = ""
    belo_refresh_token: str = ""
    belo_client_id: str = ""
    belo_token_endpoint: str = "https://bifrost.belo.app/oauth/token"
    belo_public_base_url: str = ""
    belo_default_rate: float = 1280.0
    belo_allow_local_token_file: bool = False
    cron_secret: str = ""
    belo_token_key: str = ""
    app_public_url: str = ""
    agent_max_steps: int = 5
    agent_timeout_seconds: float = 22.0

    @property
    def has_supabase(self) -> bool:
        return bool(self.supabase_url and self.supabase_service_role_key)

    @property
    def has_deepseek(self) -> bool:
        return bool(self.deepseek_api_key)

    @property
    def has_belo_env_tokens(self) -> bool:
        return bool(self.belo_access_token or self.belo_refresh_token)

    @property
    def jwks_url(self) -> str:
        base = self.supabase_url.rstrip("/")
        return f"{base}/auth/v1/.well-known/jwks.json" if base else ""


def _normalize_supabase_url(value: str) -> str:
    url = value.strip().rstrip("/")
    if url.endswith("/rest/v1"):
        url = url[: -len("/rest/v1")].rstrip("/")
    return url


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    default_local_file = not bool(os.getenv("VERCEL"))
    return Settings(
        app_version=os.getenv("APP_VERSION", "0.1.0"),
        app_mode=os.getenv("APP_MODE", "demo"),
        supabase_url=_normalize_supabase_url(os.getenv("SUPABASE_URL", "")),
        supabase_service_role_key=os.getenv("SUPABASE_SERVICE_ROLE_KEY", "").strip(),
        supabase_jwt_secret=os.getenv("SUPABASE_JWT_SECRET", "").strip(),
        deepseek_api_key=os.getenv("DEEPSEEK_API_KEY", "").strip().strip('"').strip("'"),
        deepseek_base_url=os.getenv("DEEPSEEK_BASE_URL", "https://api.deepseek.com").strip(),
        deepseek_model=os.getenv("DEEPSEEK_MODEL", "deepseek-chat").strip(),
        deepseek_timeout_seconds=float(os.getenv("DEEPSEEK_TIMEOUT_SECONDS", "12.0")),
        cors_origins=_split_csv(os.getenv("CORS_ORIGINS")),
        belo_mcp_url=os.getenv("BELO_MCP_URL", "https://b2b.belo.app/mcp").strip(),
        belo_oauth_discovery_url=os.getenv(
            "BELO_OAUTH_DISCOVERY_URL",
            "https://bifrost.belo.app/.well-known/oauth-authorization-server",
        ).strip(),
        belo_access_token=os.getenv("BELO_ACCESS_TOKEN", "").strip(),
        belo_refresh_token=os.getenv("BELO_REFRESH_TOKEN", "").strip(),
        belo_client_id=os.getenv("BELO_CLIENT_ID", "").strip(),
        belo_token_endpoint=os.getenv(
            "BELO_TOKEN_ENDPOINT", "https://bifrost.belo.app/oauth/token"
        ).strip(),
        belo_public_base_url=os.getenv("BELO_PUBLIC_BASE_URL", "").strip(),
        belo_default_rate=float(os.getenv("BELO_DEFAULT_RATE", "1280.0")),
        belo_allow_local_token_file=_parse_bool(
            os.getenv("BELO_ALLOW_LOCAL_TOKEN_FILE"), default_local_file
        ),
        cron_secret=os.getenv("CRON_SECRET", "").strip(),
        belo_token_key=os.getenv("BELO_TOKEN_KEY", "").strip(),
        app_public_url=os.getenv("APP_PUBLIC_URL", "").strip(),
        agent_max_steps=int(os.getenv("AGENT_MAX_STEPS", "5")),
        agent_timeout_seconds=float(os.getenv("AGENT_TIMEOUT_SECONDS", "22.0")),
    )
