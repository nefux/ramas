from __future__ import annotations

import math


def dots(value: float | int) -> str:
    """Número con punto de miles y coma decimal, sin signo pesos: 1.250, 2,40."""
    abs_val = abs(float(value))
    rounded = round(abs_val)
    has_frac = not math.isclose(abs_val, rounded, rel_tol=0.0, abs_tol=1e-9)
    if has_frac:
        formatted = f"{abs_val:.2f}"
        int_part, dec_part = formatted.split(".")
    else:
        int_part = str(int(rounded))
        dec_part = None

    int_with_dots = f"{int(int_part):,}".replace(",", ".")
    sign = "−" if float(value) < 0 else ""
    return f"{sign}{int_with_dots},{dec_part}" if dec_part is not None else f"{sign}{int_with_dots}"


def money(value: float | int, *, signed: bool = False) -> str:
    """Dólares: US$2.074, +US$184, −US$48, +US$2,40."""
    v = float(value)
    if v < 0:
        sign = "−"
    elif signed and v != 0:
        sign = "+"
    else:
        sign = ""
    return f"{sign}US${dots(abs(v))}"


def ars(value: float | int) -> str:
    """Pesos argentinos, sin decimales: $1.075.200."""
    return f"${dots(round(float(value)))}"
