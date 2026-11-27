/// Formato de la identidad: `$2.074`, `+$184`, `−$48`, `+$2,40` (punto de miles, coma decimal).
String money(num v, {bool signed = false}) {
  final sign = v < 0 ? '−' : (signed ? '+' : '');
  return '$sign\$${dots(v.abs())}';
}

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
