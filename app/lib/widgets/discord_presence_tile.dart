import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/discord_presence.dart';

class DiscordPresenceTile extends ConsumerStatefulWidget {
  const DiscordPresenceTile({super.key});

  @override
  ConsumerState<DiscordPresenceTile> createState() =>
      _DiscordPresenceTileState();
}

class _DiscordPresenceTileState extends ConsumerState<DiscordPresenceTile> {
  bool _busy = false;

  Future<void> _toggle(DiscordLinkStatus status) async {
    setState(() => _busy = true);
    final bridge = ref.read(discordPresenceBridgeProvider);
    try {
      if (status == DiscordLinkStatus.linked) {
        await bridge.disconnect();
      } else {
        await bridge.authorize();
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Não deu para atualizar a conexão com o Discord.'),
      ));
    } finally {
      if (mounted) {
        ref.invalidate(discordLinkProvider);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(discordLinkProvider);
    final desktop = ref.watch(discordPresenceBridgeProvider).usesDesktopIpc;
    final linked = status.valueOrNull == DiscordLinkStatus.linked;
    final available =
        linked || status.valueOrNull == DiscordLinkStatus.disconnected;
    return ListTile(
      leading: const Icon(Icons.headphones_outlined),
      title: const Text('Discord Rich Presence'),
      subtitle: Text(
        status.isLoading
            ? 'Verificando disponibilidade…'
            : status.hasError
                ? 'Não deu para verificar a conexão.'
                : !available
                    ? 'Indisponível nesta versão do aplicativo.'
                    : desktop
                        ? linked
                            ? 'Ativado. A faixa aparece quando o Discord Desktop está aberto.'
                            : 'Mostra o que está tocando pelo Discord Desktop, sem vincular a conta.'
                        : linked
                            ? 'Compartilhando a faixa atual enquanto você ouve.'
                            : 'Conecte sua conta para mostrar no Discord o que está tocando.',
      ),
      trailing: _busy
          ? const SizedBox.square(
              dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : available
              ? TextButton(
                  onPressed: () => _toggle(status.valueOrNull!),
                  child: Text(desktop
                      ? (linked ? 'Desativar' : 'Ativar')
                      : (linked ? 'Desconectar' : 'Conectar')),
                )
              : null,
    );
  }
}
