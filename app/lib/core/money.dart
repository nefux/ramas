/// Formato de la identidad: `$2.074`, `+$184`, `−$48` (punto de miles siempre).
String money(num v, {bool signed = false}) {
  final n = v.abs().round().toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  final sign = v < 0 ? '−' : (signed ? '+' : '');
  return '$sign\$$n';
}
