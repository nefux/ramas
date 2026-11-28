import 'package:dio/dio.dart';

/// Qué tipo de problema hubo, para decidir qué ofrecer (reintentar, volver a entrar…).
enum AppErrorKind {
  /// Sin internet o el servidor no responde.
  offline,

  /// Tardó demasiado.
  timeout,

  /// La sesión no existe o venció.
  session,

  /// Ya no existe (p. ej. una propuesta que ya se decidió).
  notFound,

  /// Choca con el estado actual (venció, cambió el precio, ya decidida).
  conflict,

  /// Datos inválidos.
  invalid,

  /// Falla del servidor.
  server,

  /// Cualquier otra cosa.
  unknown,
}

/// Error con un mensaje listo para mostrar, en el mismo tono que la app.
class AppError implements Exception {
  const AppError(
    this.message, {
    this.kind = AppErrorKind.unknown,
    this.status,
    this.code,
    this.link,
  });

  final String message;
  final AppErrorKind kind;
  final int? status;

  /// `status` que manda el backend en el cuerpo (p. ej. `awaiting_approval`).
  final String? code;

  /// Link para seguir afuera (p. ej. aprobar la operación en belo).
  final String? link;

  /// belo pide aprobar la operación en su app (biometría/PIN).
  bool get awaitingBelo => code == 'awaiting_approval';

  /// Vale la pena reintentar solo (sin que el usuario cambie nada).
  bool get retryable =>
      kind == AppErrorKind.offline ||
      kind == AppErrorKind.timeout ||
      kind == AppErrorKind.server;

  /// No llegamos al servidor: se puede seguir con la cuenta de ejemplo local.
  bool get isConnection =>
      kind == AppErrorKind.offline || kind == AppErrorKind.timeout;

  /// Traduce cualquier excepción a un [AppError].
  factory AppError.from(Object e) {
    if (e is AppError) return e;
    if (e is DioException) {
      final inner = e.error;
      return inner is AppError ? inner : _fromDio(e);
    }
    return const AppError('Algo salió mal. Probá de nuevo en unos segundos.');
  }

  static AppError _fromDio(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const AppError(
          'El servidor tardó demasiado en responder. Probá de nuevo.',
          kind: AppErrorKind.timeout,
        );
      case DioExceptionType.connectionError:
        return const AppError(
          'No pudimos conectarnos. Revisá tu conexión a internet.',
          kind: AppErrorKind.offline,
        );
      case DioExceptionType.cancel:
        return const AppError('Se canceló la operación.');
      case DioExceptionType.badCertificate:
        return const AppError(
          'No pudimos verificar el servidor. Probá más tarde.',
          kind: AppErrorKind.server,
        );
      case DioExceptionType.badResponse:
      case DioExceptionType.unknown:
        break;
    }
    final res = e.response;
    final status = res?.statusCode;
    if (res == null) {
      // Error sin respuesta (en web, CORS o red caída se ven así).
      return const AppError(
        'No pudimos conectarnos. Revisá tu conexión a internet.',
        kind: AppErrorKind.offline,
      );
    }
    final detail = _detail(res.data);
    final kind = switch (status) {
      401 || 403 => AppErrorKind.session,
      404 => AppErrorKind.notFound,
      409 => AppErrorKind.conflict,
      400 || 422 => AppErrorKind.invalid,
      final s? when s >= 500 => AppErrorKind.server,
      _ => AppErrorKind.unknown,
    };
    final fallback = switch (kind) {
      AppErrorKind.session => 'Tu sesión venció. Volvé a entrar.',
      AppErrorKind.notFound => 'No encontramos lo que buscabas.',
      AppErrorKind.conflict => 'Esto cambió mientras lo mirabas. Actualizamos.',
      AppErrorKind.invalid => 'Los datos enviados no son válidos.',
      AppErrorKind.server =>
        'Tuvimos un problema en el servidor. Probá en unos segundos.',
      _ => 'Algo salió mal. Probá de nuevo en unos segundos.',
    };
    final body = res.data;
    String? str(String k) =>
        body is Map && body[k] is String ? body[k] as String : null;
    return AppError(
      detail ?? fallback,
      kind: kind,
      status: status,
      code: str('status'),
      link: str('approval_url'),
    );
  }

  /// El backend responde `{"detail": "..."}` (o `message`) ya en lenguaje simple.
  static String? _detail(Object? data) {
    if (data is Map) {
      for (final k in ['message', 'detail']) {
        final v = data[k];
        if (v is String && v.trim().isNotEmpty) return v;
      }
    }
    return null;
  }

  @override
  String toString() => 'AppError($kind, $status): $message';
}
