import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Pinta html y body: Safari 26 tiñe su barra con el fondo de body.
void setPageColor(String cssColor) {
  final doc = globalContext['document'] as JSObject;
  for (final el in ['documentElement', 'body']) {
    final node = doc[el] as JSObject?;
    (node?['style'] as JSObject?)?['backgroundColor'] = cssColor.toJS;
  }
}
