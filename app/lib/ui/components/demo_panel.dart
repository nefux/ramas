import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/app_error.dart';
import '../../data/repository.dart';
import '../../state/providers.dart';
import 'brand.dart';
import 'ramas_button.dart';
import 'states.dart';

/// Eventos del simulador (§4.4, solo demo): lo que en real pasaría solo.
final _events =
    <(IconData, String, String, Future<String> Function(Repository))>[
      (
        Icons.payments_outlined,
        'Entra mi cobro',
        r'Te pagan US$1.200',
        (r) => r.income(1200),
      ),
      (
        Icons.trending_up_rounded,
        'Dólar sube 5 %',
        'Cambia la cotización',
        (r) => r.rateChange(.05),
      ),
      (
        Icons.trending_down_rounded,
        'Dólar baja 5 %',
        'Cambia la cotización',
        (r) => r.rateChange(-.05),
      ),
      (
        Icons.update_rounded,
        'Pasan 7 días',
        'Vence lo pendiente, rinde lo guardado',
        (r) => r.tick(7),
      ),
    ];

/// Hoja "Simulador": dispara eventos de la cuenta de ejemplo y avisa qué pasó.
Future<void> showDemoPanel(
  BuildContext context,
  WidgetRef ref,
) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: RamasColors.cream,
  showDragHandle: true,
  isScrollControlled: true,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(RamasRadius.m)),
  ),
  builder: (c) => SheetBody(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('MODO DEMO', style: monoLabel()),
          const SizedBox(height: 6),
          Text(
            'Simulá lo que pasa en tu cuenta',
            style: h3(color: RamasColors.ink, size: 24),
          ),
          const SizedBox(height: 4),
          Text(
            'En la app real esto pasa solo. Mirá cómo reacciona tu agente.',
            style: sans(14, color: RamasColors.inkSoft, height: 1.4),
          ),
          const SizedBox(height: 14),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.55,
            children: [
              for (final (icon, label, sub, run) in _events)
                Material(
                  color: RamasColors.card,
                  borderRadius: BorderRadius.circular(RamasRadius.s),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(RamasRadius.s),
                    onTap: () {
                      Navigator.pop(c);
                      act<String>(context, ref, run, done: (msg) => msg);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Icon(icon, color: RamasColors.violet),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                style: sans(15, w: FontWeight.w700, ls: -.02),
                              ),
                              Text(
                                sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: sans(12, color: RamasColors.inkSoft),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          RamasButton(
            'Reiniciar demo',
            kind: RamasButtonKind.soft,
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              final router = GoRouter.of(context);
              Navigator.pop(c);
              try {
                await resetDemo(ref); // cuenta de ejemplo nueva
                router.go('/inicio');
                showNotice(
                  messenger,
                  'Demo reiniciada: cuenta de ejemplo nueva.',
                );
              } on Object catch (e) {
                showNotice(messenger, AppError.from(e).message, error: true);
              }
            },
          ),
        ],
      ),
    ),
  ),
);

/// Pastilla "Demo" del encabezado: abre el simulador.
class DemoButton extends ConsumerWidget {
  const DemoButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      // Cuentas registradas: el simulador no existe (el backend responde 403).
      !ref.watch(isDemoProvider)
      ? const SizedBox.shrink()
      : Material(
          color: RamasColors.cream.withValues(alpha: .14),
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => showDemoPanel(context, ref),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  const Icon(
                    Icons.science_outlined,
                    size: 14,
                    color: RamasColors.cream,
                  ),
                  Text('SIMULAR', style: monoLabel(color: RamasColors.cream)),
                ],
              ),
            ),
          ),
        );
}
