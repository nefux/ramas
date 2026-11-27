/// Dólares: `US$2.074`, `+US$184`, `−US$48`, `+US$2,40`. En Argentina "$" solo
/// significa pesos, así que los dólares siempre llevan "US$".
String money(num v, {bool signed = false}) {
  final sign = v < 0
      ? '−'
      : (signed && v != 0 ? '+' : ''); // el cero no lleva signo
  return '${sign}US\$${dots(v.abs())}';
}

/// Pesos argentinos, sin decimales: `$1.075.200`.
String ars(num v) => '\$${dots(v.round())}';

/// Número con punto de miles y coma decimal, sin signo pesos: `1.250`, `2,40`.
String dots(num v) {
  final a = v.abs();
  final frac = a != a.roundToDouble();
  final parts = (frac ? a.toStringAsFixed(2) : a.round().toString()).split('.');
  final int = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return '${v < 0 ? '−' : ''}$int${frac ? ',${parts[1]}' : ''}';
}
