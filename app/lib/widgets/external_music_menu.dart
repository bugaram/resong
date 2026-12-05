import 'package:flutter/material.dart';

import '../core/external_music_provider.dart';
import 'open_catalog_page.dart';

Future<void> showExternalMusicMenu(BuildContext context, String query) async {
  final provider = await showModalBottomSheet<ExternalMusicProvider>(
    context: context,
    useRootNavigator: true,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(
            title: Text('Outros serviços de música'),
            subtitle: Text(
                'Abrem fora do resong. A disponibilidade depende do serviço.'),
          ),
          for (final provider in ExternalMusicProvider.values)
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: Text(provider.label),
              subtitle: Text(provider.supportsSearch && query.trim().isNotEmpty
                  ? 'Buscar no serviço'
                  : 'Abrir página de música'),
              onTap: () => Navigator.of(sheet).pop(provider),
            ),
        ],
      ),
    ),
  );
  if (provider != null && context.mounted) {
    await openCatalogPage(context, provider.destination(query));
  }
}
