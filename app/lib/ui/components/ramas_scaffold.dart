import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';

/// Franja violeta arriba (lo importante) + hoja crema abajo (detalle y botones).
class RamasScaffold extends StatelessWidget {
  const RamasScaffold({
    super.key,
    required this.header,
    required this.body,
    this.bottomBar,
  });
  final Widget header;
  final Widget body;
  final Widget? bottomBar;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: RamasColors.violet,
    bottomNavigationBar: bottomBar,
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
            child: Align(alignment: Alignment.centerLeft, child: header),
          ),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: RamasColors.cream,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(RamasRadius.m),
                ),
              ),
              padding: const EdgeInsets.all(24),
              child: body,
            ),
          ),
        ],
      ),
    ),
  );
}
