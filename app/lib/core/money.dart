/// Formato de la identidad: `$2.074`, `+$184`, `−$48`, `+$2,40` (punto de miles, coma decimal).
String money(num v, {bool signed = false}) {
  final a = v.abs();
  final frac = a != a.roundToDouble();
  final parts = (frac ? a.toStringAsFixed(2) : a.round().toString()).split('.');
  final int = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  final sign = v < 0 ? '−' : (signed ? '+' : '');
  return '$sign\$$int${frac ? ',${parts[1]}' : ''}';
}
