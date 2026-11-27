/// Color de fondo de la página web (lo que Safari/Chrome muestran bajo sus barras).
/// En móvil y tests no hace nada.
library;

export 'page_color_stub.dart'
    if (dart.library.js_interop) 'page_color_web.dart';
