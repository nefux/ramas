import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/layout.dart';
import '../../core/router.dart';
import '../../core/money.dart';
import '../../data/app_error.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../components/account_button.dart';
import '../components/agent_sheet.dart';
import '../components/brand.dart';
import '../components/first_steps.dart';
import '../components/desk.dart';
import '../components/charts.dart';
import '../components/demo_panel.dart';
import '../components/onboarding.dart';
import '../components/motion.dart';
import '../components/motion_extra.dart';
import 'plan_opciones_screen.dart';
import '../components/ramas_scaffold.dart';
import '../components/states.dart';

class InicioScreen extends ConsumerWidget {
  const InicioScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final acc = ref.watch(accountProvider);
    final pending = ref.watch(proposalsProvider).value ?? const <Proposal>[];
    final hidden = ref.watch(hideAmountsProvider);
    return RamasScaffold(
      wide: true,
      brand: false, // ya tiene el logo en su cabecera
      aside: const _InicioAside(),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            children: [
              // Con riel, el logo ya está en el riel.
              if (!context.windowSize.hasRail) const RamasLogo(size: 28),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const DemoButton(),
                        const _BeloActions(),
                        IconButton(
                          tooltip: 'Preguntarle a mi agente',
                          color: RamasColors.cream,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 38,
                            minHeight: 38,
                          ),
                          onPressed: () => showAgentSheet(
                            context,
                            ref,
                            screenContext: 'Inicio',
                          ),
                          icon: const Icon(Icons.chat_bubble_outline_rounded),
                        ),
                        IconButton(
                          tooltip: 'Cómo funciona',
                          color: RamasColors.cream,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 38,
                            minHeight: 38,
                          ),
                          onPressed: () => showOnboarding(context, ref),
                          icon: const Icon(Icons.help_outline_rounded),
                        ),
                        const SizedBox(width: 2),
                        const AccountButton(),
                      ],
                    ),
                  ),
                ),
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
                      ? (acc.isLoading
                            ? const Align(
                                alignment: Alignment.centerLeft,
                                child: SkeletonBox(
                                  width: 190,
                                  height: 46,
                                  onViolet: true,
                                ),
                              )
                            : const SizedBox.shrink())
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
          if (!acc.hasValue && acc.isLoading)
            const SkeletonBox(width: 170, height: 14, onViolet: true)
          else
            Text(
              acc.hasValue
                  ? 'pesos + dólares + rendimiento, en dólares · 1 US\$ = ${ars(acc.requireValue.rate)}'
                  : '',
              style: sans(13.5, color: RamasColors.onViolet),
            ),
        ],
      ),
      body: acc.ui(
        loading: const Skeleton(
          rows: [(1.0, 74.0), (1.0, 74.0), (1.0, 74.0), (1.0, 170.0)],
        ),
        (a) => RefreshIndicator(
          color: RamasColors.violet,
          onRefresh: () async {
            // Conectada a belo: primero traer saldos reales (y propuestas).
            if (a.isBelo) await syncBelo(context, ref);
            refreshAll(ref);
            await ref.read(accountProvider.future).catchError((_) => a);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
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
              const FirstStepsCard(),
              // En pantallas anchas: armar plan a la izquierda, tu plata a la derecha.
              AdaptiveColumns(
                breakpoint: 700,
                primaryFlex: 1,
                secondaryFlex: 1,
                primary: [
                  Text('ARMÁ TU PLAN', style: monoLabel()),
                  const SizedBox(height: 8),
                  const FadeSlideIn(i: 1, child: PlanChoices()),
                  const SizedBox(height: 6),
                  Text(
                    'Se prueban con tus últimos 6 meses. No se mueve plata.',
                    style: sans(12.5, color: RamasColors.inkSoft),
                  ),
                  const SizedBox(height: 18),
                ],
                secondary: [
                  FadeSlideIn(
                    i: 2,
                    child: MoneyDonut([
                      (
                        'Pesos',
                        a.pesos,
                        RamasColors.ochre,
                        // En pesos, y cuánto es en dólares (lo que suma al total).
                        '${ars(a.pesos * a.rate)} (${money(a.pesos)})',
                      ),
                      (
                        'Dólares',
                        a.dolares,
                        RamasColors.violet,
                        money(a.dolares),
                      ),
                      (
                        'Rendimiento',
                        a.rendimiento,
                        RamasColors.green,
                        money(a.rendimiento),
                      ),
                    ], hidden: hidden),
                  ),
                ],
              ),
            ],
          ),
        ),
        retry: () => refreshAll(ref),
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

/// Escritorio: tu plan activo y lo último que pasó, siempre a la vista.
class _InicioAside extends ConsumerWidget {
  const _InicioAside();

  static IconData iconFor(HistoryIcon i) => switch (i) {
    HistoryIcon.guardar => Icons.savings_outlined,
    HistoryIcon.rend => Icons.trending_up_rounded,
    HistoryIcon.no => Icons.block_rounded,
    HistoryIcon.espera => Icons.schedule_rounded,
    HistoryIcon.plan => Icons.call_split_rounded,
    HistoryIcon.pesos => Icons.payments_outlined,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final planAsync = ref.watch(planProvider);
    final plan = planAsync.value;
    final res = plan == null ? null : ref.watch(planResultProvider(plan.rule));
    final r = res?.value;
    final histAsync = ref.watch(historyProvider);
    final hist = histAsync.value ?? const <HistoryItem>[];
    final hidden = ref.watch(hideAmountsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeskSection(
          'TU PLAN',
          action: DeskLink('Ver', onTap: () => context.go('/planes')),
          child: planAsync.isLoading && !planAsync.hasValue
              ? const SkeletonBox(height: 84, onViolet: true)
              : DeskCard(
                  onTap: () => context.go('/planes'),
                  child: plan == null
                      ? Text(
                          'Todavía no tenés un plan. Armá uno: se prueba antes y no se mueve plata.',
                          style: sans(
                            13.5,
                            color: RamasColors.onViolet,
                            height: 1.4,
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 6,
                          children: [
                            Text(
                              plan.paused
                                  ? 'EN PAUSA · DESDE ${plan.since.toUpperCase()}'
                                  : 'ACTIVO · DESDE ${plan.since.toUpperCase()}',
                              style: monoLabel(
                                color: plan.paused
                                    ? RamasColors.amber
                                    : RamasColors.lime,
                              ),
                            ),
                            Text(
                              plan.rule.title,
                              style: sans(
                                15,
                                w: FontWeight.w700,
                                ls: -.02,
                                color: RamasColors.cream,
                                height: 1.3,
                              ),
                            ),
                            if (r != null)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          money(r.ganancia, signed: true),
                                          style: sans(
                                            24,
                                            w: FontWeight.w800,
                                            ls: -.04,
                                            color: RamasColors.lime,
                                          ),
                                        ),
                                        Text(
                                          'en 6 meses, contra lo que hiciste',
                                          style: sans(
                                            12.5,
                                            color: RamasColors.onViolet,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Sparkline(r.diff),
                                ],
                              )
                            else if (res?.isLoading ?? false)
                              const Padding(
                                padding: EdgeInsets.only(top: 6),
                                child: SkeletonBox(height: 44, onViolet: true),
                              ),
                          ],
                        ),
                ),
        ),
        if (histAsync.isLoading && !histAsync.hasValue) ...[
          const SizedBox(height: 28),
          const DeskSection(
            'ÚLTIMOS MOVIMIENTOS',
            child: Column(
              spacing: 8,
              children: [
                SkeletonBox(height: 54, onViolet: true),
                SkeletonBox(height: 54, onViolet: true),
              ],
            ),
          ),
        ] else if (hist.isNotEmpty) ...[
          const SizedBox(height: 28),
          DeskSection(
            'ÚLTIMOS MOVIMIENTOS',
            action: DeskLink('Ver todo', onTap: () => context.go('/historial')),
            child: Column(
              spacing: 8,
              children: [
                for (final h in hist.take(4))
                  DeskTile(
                    icon: iconFor(h.icon),
                    title: h.title,
                    sub: '${h.day} · ${h.sub}',
                    trailing: h.amount == 0
                        ? null
                        : hidden
                        ? '•••'
                        : money(h.amount),
                    onTap: () => context.go('/historial'),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Sincroniza con belo y avisa el resultado (o el error, sin romper nada).
Future<void> syncBelo(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final s = await ref.read(repositoryProvider).beloSync();
    showNotice(messenger, s.message);
  } on Object catch (e) {
    final err = AppError.from(e);
    showNotice(
      messenger,
      err.message,
      error: true,
      action: err.status == 401
          ? SnackBarAction(
              label: 'Reconectar',
              textColor: Colors.white,
              onPressed: () => router.push('/belo'),
            )
          : null,
    );
  }
}

/// Cabecera en modo belo: insignia "belo".
class _BeloActions extends ConsumerWidget {
  const _BeloActions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final acc = ref.watch(accountProvider).value;
    if (acc == null || !acc.isBelo) return const SizedBox.shrink();
    return Tooltip(
      message: acc.belotag == null
          ? 'Conectado a belo'
          : 'Conectado a belo · ${acc.belotag}',
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => context.push('/belo'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: RamasColors.lime,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              const Icon(Icons.link_rounded, size: 14, color: RamasColors.ink),
              Text('BELO', style: monoLabel(color: RamasColors.ink)),
            ],
          ),
        ),
      ),
    );
  }
}
