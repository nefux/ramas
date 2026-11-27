enum HistoryStatus { done, rejected }

class Account {
  const Account({
    required this.pesos,
    required this.dolares,
    required this.rendimiento,
  });
  final num pesos, dolares, rendimiento;
  num get total => pesos + dolares + rendimiento;
}

class Proposal {
  const Proposal({
    required this.id,
    required this.title,
    required this.amount,
    required this.why,
    required this.expiresAt,
  });
  final String id, title, why;
  final num amount;
  final DateTime expiresAt;
}

class HistoryItem {
  const HistoryItem({
    required this.id,
    required this.title,
    required this.amount,
    required this.status,
    required this.why,
  });
  final String id, title, why;
  final num amount;
  final HistoryStatus status;
}
