"""Cifrado de los tokens de belo antes de guardarlos en la base.

Con un access/refresh token de belo se puede operar la cuenta del usuario, así
que no se guardan en texto plano: si se filtra un backup o una consulta de la
tabla `belo_connections`, los tokens no sirven sin la clave del servidor.

- Clave: `BELO_TOKEN_KEY` (Fernet, 32 bytes en base64 urlsafe; generar con
  `python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"`).
- Si no está, se deriva de `SUPABASE_SERVICE_ROLE_KEY` para no romper despliegues
  existentes (mejor que texto plano; se recomienda configurar una propia).
- Valores viejos sin el prefijo `enc:v1:` se leen tal cual (compatibilidad).
"""

from __future__ import annotations

import base64
import hashlib
from functools import lru_cache

from cryptography.fernet import Fernet, InvalidToken

PREFIX = "enc:v1:"

# Campos de belo_connections que son secretos.
SECRET_FIELDS = ("access_token", "refresh_token")


@lru_cache(maxsize=4)
def _fernet(key_material: str) -> Fernet:
    try:
        return Fernet(key_material.encode())
    except (ValueError, TypeError):
        # No es una clave Fernet: se deriva una de 32 bytes a partir del texto.
        digest = hashlib.sha256(f"ramas-belo-tokens:{key_material}".encode()).digest()
        return Fernet(base64.urlsafe_b64encode(digest))


def key_material(token_key: str, fallback_secret: str) -> str:
    return token_key or fallback_secret


def encrypt(value: str | None, material: str) -> str | None:
    if not value or not material or value.startswith(PREFIX):
        return value
    return PREFIX + _fernet(material).encrypt(value.encode()).decode()


def decrypt(value: str | None, material: str) -> str | None:
    if not value or not value.startswith(PREFIX):
        return value  # vacío o guardado antes del cifrado
    if not material:
        return None
    try:
        return _fernet(material).decrypt(value[len(PREFIX) :].encode()).decode()
    except InvalidToken:
        # Clave cambiada o dato corrupto: se trata como "sin tokens" y el
        # usuario vuelve a autorizar (nunca se devuelve basura como token).
        return None


def encrypt_row(row: dict, material: str) -> dict:
    out = dict(row)
    for f in SECRET_FIELDS:
        if f in out:
            out[f] = encrypt(out[f], material)
    return out


def decrypt_row(row: dict, material: str) -> dict:
    out = dict(row)
    for f in SECRET_FIELDS:
        if f in out:
            out[f] = decrypt(out[f], material)
    return out
