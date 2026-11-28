import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../components/agent_summary.dart';
import '../components/brand.dart';
import '../components/charts.dart';
import '../components/demo_panel.dart';
import '../components/how_it_works.dart';
import '../components/motion.dart';
import '../components/motion_extra.dart';
import '../components/option_row.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

class InicioScreen extends ConsumerWidget {
  const InicioScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final acc = ref.watch(accountProvider);
    final pending = ref.watch(proposalsProvider).value ?? const <Proposal>[];
    final history = ref.watch(historyProvider).value ?? const [];
    final hidden = ref.watch(hideAmountsProvider);
    return RamasScaffold(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            children: [
              const RamasLogo(size: 28),
              const Spacer(),
              const DemoButton(),
              IconButton(
                tooltip: 'Cómo funciona',
                color: RamasColors.cream,
                onPressed: () => showHowItWorks(context),
                icon: const Icon(Icons.help_outline_rounded),
              ),
            ],
          ),
          Text(
            'HOLA · TU PLATA',
            style: monoLabel(color: RamasColors.onViolet),
          ),
          SizedBox(
            height: 60,
            child: Row(
              children: [
                Flexible(
                  child: !acc.hasValue
                      ? const SizedBox.shrink()
                      : Masked(
                          hidden: hidden,
                          text: money(acc.requireValue.total),
                          style: big(),
                          child: CountUp(acc.requireValue.total, style: big()),
                        ),
                ),
                IconButton(
                  tooltip: hidden ? 'Mostrar montos' : 'Ocultar montos',
                  color: RamasColors.onViolet,
                  onPressed: () =>
                      ref.read(hideAmountsProvider.notifier).toggle(),
                  icon: Icon(
                    hidden
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
              ],
            ),
          ),
          Text(
            acc.hasValue
                ? 'todo en dólares · 1 US\$ = ${ars(acc.requireValue.rate)}'
                : '',
            style: sans(13.5, color: RamasColors.onViolet),
          ),
        ],
      ),
      body: acc.ui(
        (a) => ListView(
          padding: const EdgeInsets.only(bottom: 16),
          children: [
            // Lo urgente primero: si el agente espera tu OK, se ve antes que nada.
            AnimatedSize(
              duration: motion(context, 250),
              child: pending.isEmpty
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: _PendingCard(
                        pending.first,
                        pending.length,
                        hidden: hidden,
                      ),
                    ),
            ),
            // Accesos rápidos (como "Utiliza tu dinero" de Zinli).
            FadeSlideIn(
              i: 1,
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: QuickAction(
                      Icons.science_outlined,
                      'Probar plan',
                      onTap: () => context.push('/plan/nuevo'),
                    ),
                  ),
                  Expanded(
                    child: QuickAction(
                      Icons.flag_outlined,
                      'Mi objetivo',
                      onTap: () => context.push('/plan/objetivo'),
                    ),
                  ),
                  Expanded(
                    child: QuickAction(
                      Icons.call_split_rounded,
                      'Mis ramas',
                      onTap: () => context.go('/planes'),
                    ),
                  ),
                  Expanded(
                    child: QuickAction(
                      Icons.history_rounded,
                      'Historial',
                      onTap: () => context.go('/historial'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            FadeSlideIn(
              i: 2,
              child: MoneyDonut([
                ('Pesos', a.pesos, RamasColors.ochre, ars(a.pesos * a.rate)),
                ('Dólares', a.dolares, RamasColors.violet, money(a.dolares)),
                (
                  'Rendimiento',
                  a.rendimiento,
                  RamasColors.green,
                  money(a.rendimiento),
                ),
              ], hidden: hidden),
            ),
            const SizedBox(height: 22),
            SectionTitle(
              'Ideas para empezar',
              action: 'Ver todas',
              onAction: () => context.go('/planes'),
            ),
            const FadeSlideIn(i: 3, child: IdeasCarousel()),
            const SizedBox(height: 6),
            Text(
              'Se prueban con tus últimos 6 meses. No se mueve plata.',
              style: sans(12.5, color: RamasColors.inkSoft),
            ),
            const SizedBox(height: 22),
            FadeSlideIn(
              i: 5,
              child: AgentSummary(
                history: history,
                pending: pending.length,
                hidden: hidden,
              ),
            ),
          ],
        ),
        retry: () => ref.invalidate(accountProvider),
      ),
    );
  }
}

/// Aviso ámbar tocable: "Tu agente espera tu OK".
class _PendingCard extends StatelessWidget {
  const _PendingCard(this.p, this.count, {this.hidden = false});
  final Proposal p;
  final int count;
  final bool hidden;

  @override
  Widget build(BuildContext context) => Material(
    color: RamasColors.amberSoft,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(22),
      side: const BorderSide(color: RamasColors.amber, width: 1.5),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => context.go('/aprobar'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          spacing: 12,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: RamasColors.amber,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.notifications_active_rounded,
                color: RamasColors.ink,
                size: 20,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    count > 1
                        ? 'Tu agente espera tu OK ($count)'
                        : 'Tu agente espera tu OK',
                    style: sans(15, w: FontWeight.w700, ls: -.02),
                  ),
                  Text(
                    hidden
                        ? 'Tenés una propuesta para revisar'
                        : '${p.action} · Revisar',
                    style: sans(13, color: const Color(0xFF8A5A00)),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: RamasColors.ink),
          ],
        ),
      ),
    ),
  );
}
