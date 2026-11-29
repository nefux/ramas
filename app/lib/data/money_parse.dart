import 'simulation.dart';

/// Montos en texto libre con jerga argentina (mismo criterio que el backend,
/// `parse_money` en `api/_ramas/interpreter.py`).
///
/// - Dólares: "US$300", "3 lucas verdes" (miles de US$), "500 dólares", "1,5k usd".
/// - Pesos: "$2.000.000" ("$" solo = pesos en Argentina), "50 lucas" (miles de $),
///   "2 palos" / "3 millones" (millones de $), "100 mil pesos".
/// - Sin moneda ("3 mil"): se toma en dólares (la app trabaja en US$).
typedef ParsedMoney = ({double amount, bool pesos});

double? _num(String raw) {
  var r = raw.trim();
  if (RegExp(r'^\d{1,3}(?:\.\d{3})+$').hasMatch(r)) r = r.replaceAll('.', '');
  return double.tryParse(r.replaceAll(',', '.'));
}

const _n = r'(\d+(?:[.,]\d+)*)';

final _checks = <(RegExp, double, bool)>[
  (RegExp('$_n\\s*(?:lucas|mil)\\s+verdes'), 1000, false),
  (
    RegExp(
      '$_n\\s*(?:mil|k)\\s*(?:de\\s+)?(?:d[oó]lares|usd|usdt|usdc|us\\\$)',
    ),
    1000,
    false,
  ),
  (
    RegExp(
      '$_n\\s*(?:millones?|palos?)\\s+(?:de\\s+)?(?:d[oó]lares|usd|verdes)',
    ),
    1000000,
    false,
  ),
  (RegExp('$_n\\s*(?:millones?|palos?)(?:\\s+de\\s+pesos)?'), 1000000, true),
  (RegExp('$_n\\s*(?:lucas|mil\\s+pesos)'), 1000, true),
  (RegExp('(?:us\\\$|usd)\\s*$_n'), 1, false),
  (RegExp('(?<![a-z])\\\$\\s*$_n'), 1, true),
  (RegExp('$_n\\s*(?:d[oó]lares|usd|usdt|usdc|verdes)'), 1, false),
  (RegExp('$_n\\s*(?:pesos|ars)\\b'), 1, true),
  (RegExp('$_n\\s*(?:mil|k)\\b'), 1000, false),
];

ParsedMoney? parseMoney(String text) {
  final t = text
      .toLowerCase()
      .replaceAll(r'u$s', r'us$')
      .replaceAll(r'u$d', r'us$');
  for (final (re, mult, pesos) in _checks) {
    final m = re.firstMatch(t);
    if (m == null) continue;
    final v = _num(m.group(1)!);
    if (v != null) return (amount: v * mult, pesos: pesos);
  }
  return null;
}

/// Monto en US$: si vino en pesos, se convierte con la cotización de hoy.
double? parseUsd(String text) {
  final p = parseMoney(text);
  if (p == null) return null;
  return p.pesos ? p.amount / RatesHistory.today : p.amount;
}
