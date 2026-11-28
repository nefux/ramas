import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../state/auth.dart';
import '../../state/providers.dart';
import 'states.dart';

/// Cabecera: con cuenta, un avatar con su inicial y menú (quién sos, cerrar
/// sesión); sin cuenta, la pastilla "Entrar".
class AccountButton extends ConsumerWidget {
  const AccountButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).value;
    if (user == null) {
      return TextButton(
        onPressed: () => context.push('/login'),
        style: TextButton.styleFrom(
          foregroundColor: RamasColors.cream,
          backgroundColor: RamasColors.cream.withValues(alpha: .14),
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          minimumSize: const Size(0, 34),
        ),
        child: Text(
          'Entrar',
          style: sans(13, w: FontWeight.w700, color: RamasColors.cream),
        ),
      );
    }
    return MenuAnchor(
      style: const MenuStyle(
        backgroundColor: WidgetStatePropertyAll(RamasColors.cream),
      ),
      builder: (context, menu, _) => Semantics(
        button: true,
        label: 'Tu cuenta, ${user.handle}',
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => menu.isOpen ? menu.close() : menu.open(),
          child: Tooltip(
            message: user.handle,
            child: CircleAvatar(
              radius: 17,
              backgroundColor: RamasColors.lime,
              child: Text(
                user.initial,
                style: sans(15, w: FontWeight.w800, color: RamasColors.ink),
              ),
            ),
          ),
        ),
      ),
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(user.handle, style: sans(15, w: FontWeight.w800, ls: -.02)),
              Text(user.email, style: sans(13, color: RamasColors.inkSoft)),
            ],
          ),
        ),
        const Divider(height: 1, color: RamasColors.border),
        MenuItemButton(
          leadingIcon: const Icon(Icons.link_rounded, size: 20),
          onPressed: () => context.push('/belo'),
          child: Text(
            ref.watch(accountProvider).value?.isBelo ?? false
                ? 'Tu belo'
                : 'Conectar belo',
            style: sans(14.5, w: FontWeight.w600),
          ),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.logout_rounded, size: 20),
          onPressed: () async {
            final router = GoRouter.of(context);
            final messenger = ScaffoldMessenger.of(context);
            await ref.read(sessionProvider.notifier).signOut();
            refreshAll(ref); // lo que se ve ahora es de la cuenta de ejemplo
            router.go('/');
            showNotice(messenger, 'Cerraste sesión. ¡Hasta pronto!');
          },
          child: Text('Cerrar sesión', style: sans(14.5, w: FontWeight.w600)),
        ),
      ],
    );
  }
}
