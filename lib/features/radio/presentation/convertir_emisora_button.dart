import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/di/providers.dart';
import '../../../core/i18n/i18n.dart';
import '../../../shared/widgets/app_icons.dart';
import '../../../shared/widgets/aviso.dart';
import '../application/radio_providers.dart';
import '../domain/emisoras.dart';

/// «Convertir en emisora»: solo con [minPistasEmisora] canciones del PC o más,
/// para que la emisora tenga variedad. La clave (`playlist:<id>`,
/// `artista:<id>`) es la misma que en el PC: si también la conviertes allí,
/// las dos suenan igual a la misma hora.
class ConvertirEmisoraButton extends ConsumerWidget {
  const ConvertirEmisoraButton({
    super.key,
    required this.origen,
    required this.id,
    required this.tema,
    required this.canciones,
  });

  final OrigenEmisora origen;
  final int id;
  final String tema;
  final int canciones;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (id <= 0) {
      return const SizedBox.shrink();
    }
    final bool alcanza = canciones >= minPistasEmisora;
    return IconButton(
      tooltip: alcanza
          ? tr('Convertir en emisora')
          : tr(
              'Convertir en emisora: necesita {n} canciones',
              <String, Object?>{'n': minPistasEmisora},
            ),
      icon: const Icon(AppIcons.wifi),
      onPressed: !alcanza
          ? null
          : () async {
              await convertirEnEmisora(
                ref.read(syncStateDaoProvider),
                origen,
                id,
                tema,
              );
              if (context.mounted) {
                avisar(context, tr('Emisora creada en la radio'));
                context.push('/radio');
              }
            },
    );
  }
}
