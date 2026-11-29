"""Simulador con cotizaciones reales y avisos del intérprete según el dólar."""

from __future__ import annotations

from api._ramas.interpreter import parse_plan_fallback, _build_understood_response
from api._ramas.schemas import PlanRule
from api._ramas.simulator import RATE_CLOSE, _buy_usd, _Wallet, rate_warnings, simulate_plan


def _sim(**rule):
    return simulate_plan(PlanRule(**rule))


def test_comprar_dolares_gana_cuando_el_dolar_sube_y_pierde_cuando_baja():
    s = _sim(kind="save_pct", value=30)
    sep, oct_ = s.detail[3], s.detail[4]
    assert sep.rate_change_pct > 0 and sep.delta > 0  # el dólar subió: tus dólares valen más
    assert oct_.rate_change_pct < 0 and oct_.delta < 0  # bajó: quedaste abajo ese mes
    assert s.con_plan[-1] - s.hecho[-1] == sum(m.delta for m in s.detail) or abs(
        (s.con_plan[-1] - s.hecho[-1]) - sum(m.delta for m in s.detail)
    ) <= 3  # el total es la suma de los meses (redondeo)
    assert s.rates == [round(r) for r in RATE_CLOSE]
    assert s.usd_moved == 2160 and s.active_months == 6


def test_respeta_limite_y_colchon():
    s = _sim(kind="save_pct", value=80, limit=300)
    assert all(m.usd_moved <= 300 for m in s.detail)
    # Colchón: nunca deja los pesos por debajo de lo que el usuario fijó.
    w = _Wallet(pesos=600_000, dolares=0)
    bought = _buy_usd(w, 500, 1200, PlanRule(kind="save_pct", value=30, cushion=400_000))
    assert w.pesos >= 400_000 and round(bought) == round(200_000 / 1200)


def test_umbral_que_nunca_se_cumple_no_hace_nada_y_se_avisa():
    s = _sim(kind="buy_on_rate", value=1100)
    assert s.active_months == 0 and s.con_plan == s.hecho
    assert "nunca se habría activado" in s.summary
    assert any("nunca bajó" in w for w in rate_warnings(PlanRule(kind="buy_on_rate", value=1100)))


def test_umbral_sobre_la_cotizacion_de_hoy_se_avisa():
    ws = rate_warnings(PlanRule(kind="buy_on_rate", value=1400))
    assert any("se activaría enseguida" in w for w in ws)


def test_pasar_a_pesos_cuando_baja_pierde_si_el_dolar_rebota():
    s = _sim(kind="convert_on_rate", value=1250)
    assert s.con_plan[-1] < s.hecho[-1]
    assert any("rebota" in i for i in s.insights)


def test_poner_a_rendir_suma_todos_los_meses():
    s = _sim(kind="yield_idle", value=7)
    assert all(m.delta > 0 for m in s.detail)
    assert _sim(kind="yield_idle", value=3).con_plan[-1] > _sim(kind="yield_idle", value=20).con_plan[-1]


def test_meta_deja_de_apartar_al_cumplirse():
    s = _sim(kind="save_goal", value=25, goal=600)
    assert s.usd_moved == 600
    assert "Meta cumplida" in (s.detail[2].action or "")


def test_escenarios_dolar_igual_no_cambia_compras_y_sube_gana():
    s = _sim(kind="save_pct", value=30)
    sube, igual, baja = (x.delta for x in s.scenarios)
    assert sube > 0 and igual == 0 and baja < 0


def test_interprete_agrega_equivalencia_en_pesos_y_respeta_lo_asumido_por_la_ia():
    rule = parse_plan_fallback("guardar el 30 % de lo que cobro")
    res = _build_understood_response(rule, extra_warnings=["Asumí que es de cada cobro."])
    assert res.warnings[0] == "Asumí que es de cada cobro."
    assert any("al cambio de hoy" in w for w in res.warnings)


def test_montos_en_pesos_y_dolares_con_jerga_argentina():
    from api._ramas.interpreter import parse_money

    assert parse_money("juntar $2.000.000") == (2_000_000, "ARS")  # "$" solo = pesos
    assert parse_money("50 lucas") == (50_000, "ARS")
    assert parse_money("3 lucas verdes") == (3_000, "USD")
    assert parse_money("2 palos") == (2_000_000, "ARS")
    assert parse_money("100 mil pesos") == (100_000, "ARS")
    assert parse_money("us$300") == (300, "USD")
    assert parse_money("1,5k usd") == (1_500, "USD")


def test_plan_y_objetivo_en_pesos_se_convierten_con_la_cotizacion():
    from api._ramas.interpreter import parse_goal_fallback

    rule = parse_plan_fallback("apartar 50 lucas por mes")
    assert rule is not None and rule.value == 40  # $50.000 / 1.280 ≈ US$39 → 40
    goal = parse_goal_fallback("juntar 3 millones de pesos en un año")
    assert goal.amount_usd == 2344 and goal.months == 12
    assert "como pesos" in goal.summary
