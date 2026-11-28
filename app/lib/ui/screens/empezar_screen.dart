import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../state/auth.dart';
import '../../state/providers.dart';
import '../components/brand.dart';
import '../components/desk.dart';
import '../components/onboarding.dart';
import '../components/option_row.dart';
import '../components/ramas_scaffold.dart';
import 'plan_opciones_screen.dart' show PlanChoices;

/// `/empezar`: lo primero después de crear la cuenta. Saluda, explica en una
/// línea qué sigue y lleva directo a armar el primer plan (sin dejarte solo en
/// Inicio). Todo se puede saltar.
class EmpezarScreen extends ConsumerWidget {
  const EmpezarScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).value;
    // Ir a un camino dejando Inicio debajo: "volver" lleva a Inicio, no acá.
    void open(String path) {
      context.go('/inicio');
      context.push(path);
    }

    return RamasScaffold(
      aside: const PlanStepsAside(0),
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          const Pill(
            'Cuenta creada',
            bg: RamasColors.lime,
            fg: RamasColors.ink,
          ),
          Text.rich(
            TextSpan(
              style: h3(size: 34),
              children: [
                TextSpan(text: 'Hola, ${user?.handle ?? ''}\n'),
                const TextSpan(
                  text: 'armemos tu plan.',
                  style: TextStyle(color: RamasColors.lime),
                ),
              ],
            ),
          ),
          Text(
            'Lo probás con 6 meses antes de usar tu plata. Después, tu agente '
            'te pide OK antes de cada movimiento.',
            style: sans(13.5, color: RamasColors.onViolet, height: 1.4),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          // Opcional: conectar la cuenta real de belo antes de armar el plan.
          const _BeloOffer(),
          Text('¿CÓMO QUERÉS EMPEZAR?', style: monoLabel()),
          const SizedBox(height: 8),
          PlanChoices(navigate: open),
          const SizedBox(height: 18),
          Text('ANTES, SI QUERÉS', style: monoLabel()),
          const SizedBox(height: 8),
          OptionRow(
            Icons.play_circle_outline_rounded,
            'Mirá cómo funciona',
            '4 pasos cortos, menos de un minuto',
            onTap: () => showOnboarding(context, ref),
          ),
          const SizedBox(height: 6),
          Center(
            child: TextButton(
              onPressed: () => context.go('/inicio'),
              child: Text(
                'Ahora no, ir al inicio',
                style: sans(14, w: FontWeight.w600, color: RamasColors.inkSoft),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tarjeta opcional "Conectá tu belo" (se puede saltar; queda en el menú).
class _BeloOffer extends ConsumerWidget {
  const _BeloOffer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(beloStatusProvider).value;
    // Sin la integración en el servidor no se ofrece (evita un callejón sin salida).
    if (status == null || !status.available || status.connected) {
      return const SizedBox.shrink();
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: RamasColors.violetSoft,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            spacing: 10,
            children: [
              const Icon(Icons.link_rounded, color: RamasColors.violet),
              Expanded(
                child: Text(
                  'Conectá tu belo',
                  style: sans(16, w: FontWeight.w800, ls: -.02),
                ),
              ),
              const Pill('Opcional', bg: Colors.white, fg: RamasColors.violet),
            ],
          ),
          Text(
            'Así ves tus saldos reales y tu agente te propone movimientos con tu plata '
            'de verdad. Nada se mueve sin tu OK.',
            style: sans(13.5, height: 1.45),
          ),
          Row(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: () => context.push('/belo?desde=registro'),
                style: FilledButton.styleFrom(
                  backgroundColor: RamasColors.violet,
                ),
                child: const Text('Conectar belo'),
              ),
              TextButton(
                onPressed: () => context.go('/inicio'),
                child: Text(
                  'Más tarde',
                  style: sans(
                    14,
                    w: FontWeight.w600,
                    color: RamasColors.inkSoft,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
