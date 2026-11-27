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
}

/// Cuenta de ejemplo en memoria.
class DemoRepository implements Repository {
  Account _acc = const Account(pesos: 2074, dolares: 412, rendimiento: 18);
  final _proposals = <Proposal>[
    Proposal(
      id: 'p1',
      title: 'Pasar 20 % de tu cobro a dólares',
      amount: 184,
      why: 'Tu regla guarda el 20 % de cada cobro en dólares.',
      expiresAt: DateTime.now().add(const Duration(hours: 23)),
    ),
  ];
  final _history = <HistoryItem>[
    const HistoryItem(
      id: 'h1',
      title: 'Guardado en dólares',
      amount: 96,
      status: HistoryStatus.done,
      why: 'Cumplía tu regla del 20 % y tú lo aprobaste.',
    ),
  ];

  @override
  Future<Account> account() async => _acc;
  @override
  Future<List<Proposal>> proposals() async => List.of(_proposals);
  @override
  Future<List<HistoryItem>> history() async => List.of(_history.reversed);

  Proposal _take(String id) {
    final p = _proposals.firstWhere((p) => p.id == id);
    _proposals.remove(p);
    return p;
  }

  @override
  Future<void> approve(String id) async {
    final p = _take(id);
    _acc = Account(
      pesos: _acc.pesos - p.amount,
      dolares: _acc.dolares + p.amount,
      rendimiento: _acc.rendimiento,
    );
    _history.add(
      HistoryItem(
        id: p.id,
        title: p.title,
        amount: p.amount,
        status: HistoryStatus.done,
        why: p.why,
      ),
    );
  }

  @override
  Future<void> reject(String id) async {
    final p = _take(id);
    _history.add(
      HistoryItem(
        id: p.id,
        title: p.title,
        amount: -p.amount,
        status: HistoryStatus.rejected,
        why: 'Dijiste "ahora no".',
      ),
    );
  }

  @override
  Future<void> simulateIncome(num amountUsd) async => _proposals.add(
    Proposal(
      id: 'p${DateTime.now().microsecondsSinceEpoch}',
      title: 'Pasar 20 % de tu cobro a dólares',
      amount: (amountUsd * .2).round(),
      why: 'Entró un cobro de ${amountUsd.round()} y tu regla guarda el 20 %.',
      expiresAt: DateTime.now().add(const Duration(hours: 24)),
    ),
  );
}
