"""
Servidor FastAPI solo para pruebas locales sin Supabase ni Flutter.

Usa `InMemoryStore` y un usuario fijo local (`local-dev-user`) para que puedas
abrir Swagger UI en http://127.0.0.1:8000/api/docs y probar todos los endpoints
con "Try it out" contra tu sesión real de belo MCP y DeepSeek.

Ejecutar desde ramas-repo:
    python -m api.local_dev
"""

from __future__ import annotations

import logging

import uvicorn

from api._ramas.auth import get_current_user_id
from api._ramas.belo_service import BeloService
from api._ramas.config import get_settings
from api._ramas.main import create_app, get_belo_service, get_store
from api._ramas.store import InMemoryStore
from belo_mcp.client import TOKEN_FILE


def create_local_app():
    store = InMemoryStore()
    settings = get_settings()
    service = BeloService(settings=settings, store=store)

    app = create_app()
    app.dependency_overrides[get_store] = lambda: store
    app.dependency_overrides[get_belo_service] = lambda: service
    app.dependency_overrides[get_current_user_id] = lambda: "local-dev-user"
    return app


local_app = create_local_app()


if __name__ == "__main__":
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
    )
    cfg = get_settings()
    has_belo_tokens = cfg.has_belo_env_tokens or (
        cfg.belo_allow_local_token_file and TOKEN_FILE.exists()
    )
    print("=" * 60)
    print("  Ramas API — Modo Revisión Local (sin Supabase / sin JWT)")
    print("=" * 60)
    print("  Swagger UI:      http://127.0.0.1:8000/api/docs")
    print(f"  belo MCP tokens: {'listos' if has_belo_tokens else 'no encontrados (ejecutá python -m belo_mcp.example)'}")
    print(f"  DeepSeek key:    {'configurada (' + cfg.deepseek_model + ', timeout ' + str(cfg.agent_timeout_seconds) + 's)' if cfg.has_deepseek else 'no configurada (usará fallback local)'}")
    print("=" * 60)
    uvicorn.run(local_app, host="127.0.0.1", port=8000, log_level="info")
