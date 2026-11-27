import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';

class MoneyText extends StatelessWidget {
  const MoneyText(this.value, {super.key, this.signed = false, this.style});
  final num value;
  final bool signed;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    money(value, signed: signed),
    style: sans(16, w: FontWeight.w800, ls: -.03).merge(style),
  );
}
