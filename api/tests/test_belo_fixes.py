"""Correcciones de la integración con belo: cifrado de tokens, modos y callback."""

from __future__ import annotations

from urllib.parse import parse_qs, urlparse

import pytest
from fastapi.testclient import TestClient

from api._ramas import secrets_box
from api._ramas.belo_service import BeloService
from api._ramas.config import Settings
from api._ramas.main import create_app
from api._ramas.store import InMemoryStore


def test_tokens_se_cifran_y_se_leen_igual():
    material = secrets_box.key_material("", "service-role-de-prueba")
    row = {"user_id": "u1", "access_token": "tok-123", "refresh_token": "ref-456", "belotag": "@ana"}
    enc = secrets_box.encrypt_row(row, material)
    assert enc["access_token"].startswith(secrets_box.PREFIX)
    assert "tok-123" not in enc["access_token"]
    assert enc["belotag"] == "@ana"  # lo que no es secreto queda igual
    assert secrets_box.decrypt_row(enc, material) == row
    # No se cifra dos veces y lo viejo en texto plano se sigue leyendo.
    assert secrets_box.encrypt(enc["access_token"], material) == enc["access_token"]
    assert secrets_box.decrypt("plano-viejo", material) == "plano-viejo"


def test_clave_equivocada_no_devuelve_basura():
    enc = secrets_box.encrypt("tok", secrets_box.key_material("", "clave-a"))
    assert secrets_box.decrypt(enc, secrets_box.key_material("", "clave-b")) is None


def test_clave_fernet_explicita():
    from cryptography.fernet import Fernet

    key = Fernet.generate_key().decode()
    enc = secrets_box.encrypt("tok", key)
    assert secrets_box.decrypt(enc, key) == "tok"


@pytest.fixture
def anyio_backend() -> str:
    return "asyncio"


@pytest.mark.anyio
async def test_desconectar_vuelve_a_live_si_la_cuenta_es_registrada():
    store = InMemoryStore()
    store.create_registered_account("u-reg", "ana_perez")
    await store.update_account("u-reg", {"mode": "belo", "belotag": "@ana"})
    svc = BeloService(Settings(), store)
    acc = await svc.disconnect("u-reg")
    assert acc["mode"] == "live"

    await store.ensure_seeded("u-demo")
    await store.update_account("u-demo", {"mode": "belo"})
    acc = await svc.disconnect("u-demo")
    assert acc["mode"] == "demo"


def test_callback_vuelve_a_la_app_y_no_refleja_html():
    client = TestClient(create_app(), follow_redirects=False)
    r = client.get(
        "/api/belo/oauth/callback",
        params={"error": "<script>alert(1)</script>"},
    )
    assert r.status_code == 303
    loc = r.headers["location"]
    assert "/#/belo?" in loc
    query = parse_qs(urlparse(loc.replace("/#/", "/")).query)
    assert query["estado"] == ["error"]
    assert "<script>" not in r.text
