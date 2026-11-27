import 'package:flutter/material.dart';

import '../../core/money.dart';

class MoneyText extends StatelessWidget {
  const MoneyText(this.value, {super.key, this.signed = false, this.style});
  final num value;
  final bool signed;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) =>
      Text(money(value, signed: signed), style: style);
}
