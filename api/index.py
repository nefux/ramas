"""Entrypoint ASGI para Vercel Serverless (Python) y ejecución local con uvicorn."""

from api._ramas.main import app

__all__ = ["app"]
