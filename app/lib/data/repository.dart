import '../core/money.dart';
import 'models.dart';

/// Contrato de datos. Hoy lo implementa [DemoRepository]; luego un `ApiRepository`
/// (dio + JWT) con los endpoints del §3.2. Flutter nunca recalcula dinero.
abstract class Repository {
  Future<Account> account();
  Future<List<Proposal>> proposals();
  Future<List<HistoryItem>> history();
  Future<void> approve(String id);
  Future<void> reject(String id);
  Future<void> simulateIncome(num amountUsd);
  Future<PlanResult> testPlan(String text);
}

/// Plan activo de la cuenta de ejemplo.
const demoPlanText = 'Guardar el 30 % de lo que cobro en dólares';

/// Cuenta de ejemplo en memoria.
class DemoRepository implements Repository {
  Account _acc = const Account(pesos: 788, dolares: 871, rendimiento: 415);
  final _proposals = <Proposal>[
    Proposal(
      id: 'p_7f3a',
      income: 1200,
      expiresAt: DateTime.now().add(const Duration(hours: 10)),
    ),
  ];
  final _history = <HistoryItem>[
    const HistoryItem(
      id: 'h6',
      day: '1 oct',
      time: '21:10',
      title: 'Activaste tu plan',
      sub: '"Guardar el 30 % de lo que cobro en dólares"',
      amount: 0,
      status: HistoryStatus.plan,
      icon: HistoryIcon.plan,
      why: 'Antes de activarlo viste qué habría pasado: **+\$184 en 6 meses**. Puedes pausarlo cuando quieras.',
      kv: [
        ('Límite por movimiento', '\$500'),
        ('Nunca tocar', '\$150 en pesos'),
      ],
      tech: 'plan v1 · regla validada',
    ),
    const HistoryItem(
      id: 'h5',
      day: '3 oct',
      time: '09:05',
      title: 'Guardaste \$360 en dólares',
      sub: 'De tu cobro de \$1.200',
      amount: 360,
      status: HistoryStatus.done,
      icon: HistoryIcon.guardar,
      why: 'Tu plan dice: **guardar el 30 % de cada cobro**.',
      kv: [('Aprobado por', 'Tú, 3 oct 09:05'), ('Resultado', 'Listo en belo')],
      tech: 'exchange.fx + transaction.approve · op 3c9d1aa',
    ),
    const HistoryItem(
      id: 'h4',
      day: '15 oct',
      time: '18:42',
      title: 'No pasaste \$200 a pesos',
      sub: 'El dólar bajó y tu plan lo propuso',
      amount: 200,
      status: HistoryStatus.rejected,
      icon: HistoryIcon.no,
      why: 'Tu agente lo propuso porque **el dólar bajó de 1.250**. Tú dijiste **"Ahora no"**. No se movió plata.',
      kv: [('Cuánto', '\$0 movidos'), ('Decidido por', 'Tú, 15 oct 18:44')],
      tech: 'propuesta p_52c1 · cancelada por el usuario',
    ),
    const HistoryItem(
      id: 'h3',
      day: '3 nov',
      time: '09:20',
      title: 'Guardaste \$360 en dólares',
      sub: 'De tu cobro de \$1.200',
      amount: 360,
      status: HistoryStatus.done,
      icon: HistoryIcon.guardar,
      why: 'Tu plan dice: **guardar el 30 % de cada cobro**.',
      kv: [
        ('Cuánto', '\$360 a dólares · \$840 a pesos'),
        ('Aprobado por', 'Tú, 3 nov 09:20'),
        ('Resultado', 'Listo en belo'),
      ],
      tech: 'exchange.fx + transaction.approve · op a1b2c3d',
    ),
    const HistoryItem(
      id: 'h2',
      day: '10 nov',
      time: '08:00',
      title: 'Ganaste por rendimiento',
      sub: 'Tus dólares guardados rindieron',
      amount: 2.4,
      status: HistoryStatus.done,
      icon: HistoryIcon.rend,
      why: 'Tu plan dice: **poner a rendir lo que no uses en 7 días**. Tus \$360 pasaron una semana sin usarse.',
      kv: [
        ('Cuánto', '+\$2,40 este mes'),
        ('Aprobado por', 'Tú, 10 nov 07:58'),
        ('Resultado', 'Listo en belo'),
      ],
      tech: 'account.yields + transaction.approve · op 9e41b02',
    ),
  ];

  @override
  Future<Account> account() async => _acc;
  @override
  Future<List<Proposal>> proposals() async => List.of(_proposals);
  @override
  Future<List<HistoryItem>> history() async => List.of(_history.reversed);

  /// Saca la propuesta pendiente; null si ya se decidió (doble toque, reintento).
  Proposal? _take(String id) {
    final i = _proposals.indexWhere((p) => p.id == id);
    return i < 0 ? null : _proposals.removeAt(i);
  }

  HistoryItem _log(Proposal p, HistoryStatus st) {
    final n = DateTime.now();
    final ok = st == HistoryStatus.done;
    return HistoryItem(
      id: p.id,
      day: 'Hoy',
      time:
          '${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}',
      title: ok
          ? 'Guardaste ${money(p.saved)} en dólares'
          : 'No guardaste ${money(p.saved)}',
      sub: p.title.replaceFirst('Llegó', 'De'),
      amount: p.saved,
      status: st,
      icon: ok ? HistoryIcon.guardar : HistoryIcon.no,
      why: ok ? p.why : 'Dijiste **"Ahora no"**. No se movió plata.',
      kv: [(ok ? 'Aprobado por' : 'Decidido por', 'Tú')],
      tech: 'propuesta ${p.id}',
    );
  }

  @override
  Future<void> approve(String id) async {
    final p = _take(id);
    if (p == null) return; // idempotente: no mueve plata dos veces
    _acc = Account(
      pesos: _acc.pesos + p.toPesos,
      dolares: _acc.dolares + p.saved,
      rendimiento: _acc.rendimiento,
    );
    _history.add(_log(p, HistoryStatus.done));
  }

  @override
  Future<void> reject(String id) async {
    final p = _take(id);
    if (p != null) _history.add(_log(p, HistoryStatus.rejected));
  }

  @override
  Future<void> simulateIncome(num amountUsd) async => _proposals.add(
    Proposal(
      id: 'p_${DateTime.now().millisecondsSinceEpoch % 100000}',
      income: amountUsd,
      expiresAt: DateTime.now().add(const Duration(hours: 24)),
    ),
  );

  @override
  Future<PlanResult> testPlan(String text) async => const PlanResult(
    months: ['jun', 'jul', 'ago', 'sep', 'oct', 'nov'],
    hecho: [1320, 1450, 1530, 1650, 1770, 1890],
    conPlan: [1362, 1510, 1578, 1759, 1914, 2074],
    scenarios: [
      ('El dólar sube 10 %', 95),
      ('El dólar queda igual', 22),
      ('El dólar baja 15 %', -48),
    ],
  );
}
