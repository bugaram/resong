// language: Dart, file: lib/screens/library_screen.dart, target: mobile-first + desktop, runtime: resong app
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solar_icons_flutter/solar_icons_flutter.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/playlist_link.dart';
import '../core/spotify_playlist_export.dart';
import '../core/theme.dart';
import '../state/library.dart';
import '../state/providers.dart';
import '../state/settings.dart';
import '../widgets/artwork.dart';
import '../widgets/collection_hero_layout.dart';
import '../widgets/image_crop_dialog.dart';
import '../widgets/liquid_wave_backdrop.dart';
import '../widgets/track_tile.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 4,
      vsync: this,
      initialIndex: ref.read(libraryTabProvider).clamp(0, 3),
    )..addListener(() {
        if (!_tabCtrl.indexIsChanging && ref.read(libraryTabProvider) != _tabCtrl.index) {
          ref.read(libraryTabProvider.notifier).state = _tabCtrl.index;
        }
      });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final palette = ref.watch(currentPaletteProvider);
    final playing = ref.watch(isPlayingProvider);
    final waveEnabled = ref.watch(settingsProvider.select((s) => s.waveEffectsEnabled));
    ref.listen<int>(libraryTabProvider, (_, next) {
      final target = next.clamp(0, 3);
      if (_tabCtrl.index != target) {
        _tabCtrl.animateTo(target);
      }
    });

    return Scaffold(
      backgroundColor: colors.bg,
      body: LiquidWaveBackdrop(
        palette: palette,
        intense: false,
        isPlaying: playing,
        animateAmbient: waveEnabled,
        child: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverAppBar(
              pinned: true,
              floating: true,
              toolbarHeight: 58,
              titleSpacing: 20,
              backgroundColor: Colors.transparent,
              title: Text('Biblioteca', style: Theme.of(context).textTheme.displayMedium?.copyWith(fontSize: 25)),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(52),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TabBar(
                    controller: _tabCtrl,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 15),
                    dividerColor: Colors.transparent,
                    indicatorSize: TabBarIndicatorSize.tab,
                    splashBorderRadius: BorderRadius.circular(20),
                    indicator: BoxDecoration(
                      color: colors.accent.withValues(alpha: colors.isDark ? 0.24 : 0.16),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: colors.accent.withValues(alpha: 0.42), width: 0.9),
                    ),
                    labelColor: colors.isDark ? Colors.white : colors.accent,
                    unselectedLabelColor: colors.textSecondary,
                    labelStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    unselectedLabelStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
                    tabs: const [
                      Tab(height: 36, text: 'Favoritos'),
                      Tab(height: 36, text: 'Playlists'),
                      Tab(height: 36, text: 'Downloads'),
                      Tab(height: 36, text: 'Recentes'),
                    ],
                  ),
                ),
              ),
            ),
          ],
          body: TabBarView(
            controller: _tabCtrl,
            children: const [
              _FavoritesTab(),
              _PlaylistsTab(),
              _DownloadsTab(),
              _RecentTab(),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- favoritos

class _FavoritesTab extends ConsumerWidget {
  const _FavoritesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorites = ref.watch(favoritesProvider);
    if (favorites.isEmpty) {
      return const _Empty(
        icon: SolarIconsBold.heart,
        title: 'Nenhum favorito ainda',
        subtitle: 'Toque no coração de uma faixa pra salvar aqui.',
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 170),
      itemCount: favorites.length,
      itemBuilder: (_, i) => TrackTile(track: favorites[i], queue: favorites, index: i, compact: true),
    );
  }
}

// ------------------------------------------------------------ recentes

class _RecentTab extends ConsumerWidget {
  const _RecentTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentProvider);
    if (recent.isEmpty) {
      return const _Empty(
        icon: SolarIconsBold.headphonesRound,
        title: 'Nada ouvido por aqui',
        subtitle: 'O que você tocar aparece nesta lista.',
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 170),
      itemCount: recent.length,
      itemBuilder: (_, i) => TrackTile(track: recent[i], queue: recent, index: i, compact: true),
    );
  }
}

// ------------------------------------------------------------ playlists

class _PlaylistsTab extends ConsumerWidget {
  const _PlaylistsTab();

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final name = await askPlaylistName(context);
    if (name == null || name.isEmpty) return;
    final p = await ref.read(playlistsProvider.notifier).create(name);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Playlist “$name” criada')));
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => LocalPlaylistScreen(id: p.id)),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final playlists = ref.watch(playlistsProvider);
    final covers = ref.watch(playlistCoversProvider);
    final accent = ref.watch(accentProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
          child: Row(
            children: [
              Text(
                '${playlists.length} ${playlists.length == 1 ? 'playlist' : 'playlists'}',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: colors.textTertiary, letterSpacing: 0.5),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => _importPlaylist(context, ref),
                icon: Icon(SolarIconsBold.downloadMinimalistic, size: 17, color: colors.textSecondary),
                label: Text('Importar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.textSecondary)),
              ),
              TextButton.icon(
                onPressed: () => _create(context, ref),
                icon: Icon(SolarIconsBold.add, size: 18, color: accent),
                label: Text('Nova', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: accent)),
              ),
            ],
          ),
        ),
        Expanded(
          child: playlists.isEmpty
              ? const _Empty(
                  icon: SolarIconsBold.playlist,
                  title: 'Nenhuma playlist',
                  subtitle: 'Crie a primeira e guarde suas faixas favoritas.',
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    const gap = 14.0;
                    const sidePad = 20.0;
                    final cols = constraints.maxWidth > 700 ? 4 : 2;
                    final cell = (constraints.maxWidth - sidePad * 2 - gap * (cols - 1)) / cols;
                    return GridView.builder(
                      padding: const EdgeInsets.fromLTRB(sidePad, 10, sidePad, 170),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisSpacing: 18,
                        crossAxisSpacing: gap,
                        mainAxisExtent: cell + 66,
                      ),
                      itemCount: playlists.length,
                      itemBuilder: (_, i) => _PlaylistCard(
                        playlist: playlists[i],
                        localCoverBytes: covers[playlists[i].id],
                        cell: cell,
                        accent: accent,
                        onOpen: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => LocalPlaylistScreen(id: playlists[i].id)),
                        ),
                        onMenu: () => _menu(context, ref, playlists[i]),
                        onSecondaryTap: (position) =>
                            showPlaylistContextMenu(context, ref, playlists[i], position),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _importPlaylist(BuildContext context, WidgetRef ref) async {
    var nameInput = '';
    var listInput = '';
    final method = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Importar playlist'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Cole um link do YouTube, YouTube Music, SoundCloud ou Spotify, ou uma lista M3U/JSPF. Para importar do arquivo da sua conta Spotify, selecione Playlist1.json ou outra parte do mesmo export.'),
            const SizedBox(height: 12),
            TextField(
              onChanged: (value) => listInput = value,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(labelText: 'Link ou lista de faixas'),
            ),
            const SizedBox(height: 10),
            TextField(
              onChanged: (value) => nameInput = value,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Nome da playlist (opcional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'file'),
            child: const Text('Escolher JSON'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'text'),
            child: const Text('Buscar faixas'),
          ),
        ],
      ),
    );
    if (method == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (method == 'file') {
        final picked = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['json']);
        if (picked == null || !context.mounted) return;
        const maxBytes = 12 * 1024 * 1024;
        if ((await picked.length() ?? 0) > maxBytes) {
          throw const FormatException('O arquivo precisa ter até 12 MB.');
        }
        final bytes = await picked.readAsBytes();
        if (bytes.length > maxBytes) throw const FormatException('O arquivo precisa ter até 12 MB.');
        listInput = utf8.decode(bytes);
      }
      if (!context.mounted) return;
      final input = listInput.trim();
      final link = PlaylistLink.parse(input);
      final isUrl = Uri.tryParse(input)?.hasAuthority == true;
      if (isUrl && link == null) {
        messenger.showSnackBar(const SnackBar(content: Text('Link não reconhecido. Use um link de playlist ou cole uma lista de faixas.')));
        return;
      }
      final spotifyExport = link == null ? parseSpotifyPlaylistExport(input) : null;
      if (method == 'file' && spotifyExport == null &&
          (!input.startsWith('{') || _parseImportedQueries(input).isEmpty)) {
        throw const FormatException('Não foi encontrado um arquivo de playlists Spotify ou JSPF válido.');
      }
      var title = 'Importada';
      var description = '';
      var expected = 0;
      final tracks = <Track>[];
      if (spotifyExport != null) {
        if (spotifyExport.isEmpty) {
          throw const FormatException('O arquivo não contém playlists do Spotify.');
        }
        final selected = spotifyExport.length == 1
            ? spotifyExport.first
            : await showDialog<SpotifyPlaylistExport>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: const Text('Selecione uma playlist'),
                  content: SizedBox(
                    width: 420,
                    height: (MediaQuery.sizeOf(dialogContext).height * 0.40).clamp(120.0, 320.0),
                    child: ListView.builder(
                      itemCount: spotifyExport.length,
                      itemBuilder: (context, index) {
                        final playlist = spotifyExport[index];
                        return ListTile(
                          title: Text(playlist.name),
                          subtitle: Text('${playlist.tracks.length} faixas'),
                          onTap: () => Navigator.pop(dialogContext, playlist),
                        );
                      },
                    ),
                  ),
                ),
              );
        if (selected == null || !context.mounted) return;
        title = selected.name;
        description = selected.description;
        expected = selected.itemCount;
        tracks.addAll(selected.tracks);
      } else if (link != null) {
        messenger.showSnackBar(const SnackBar(content: Text('Buscando faixas…')));
        final result = await Api.instance.playlistRef(link.providerId, importAll: true);
        tracks.addAll(result.tracks);
        expected = result.ref.trackCount ?? tracks.length;
        if (result.ref.title.trim().isNotEmpty) title = result.ref.title;
      } else {
        messenger.showSnackBar(const SnackBar(content: Text('Buscando faixas…')));
        final queries = _parseImportedQueries(input);
        expected = queries.length;
        for (var i = 0; i < queries.length; i += 4) {
          final found = await Future.wait(queries.skip(i).take(4).map((query) async {
            try {
              return (await Api.instance.search(query, limit: 3)).tracks.firstOrNull;
            } catch (_) {
              return null;
            }
          }));
          if (!context.mounted) return;
          tracks.addAll(found.whereType<Track>());
        }
      }
      if (!context.mounted) return;
      messenger.hideCurrentSnackBar();
      if (tracks.isEmpty) {
        messenger.showSnackBar(const SnackBar(content: Text('Nenhuma faixa disponível para importar.')));
        return;
      }
      final unique = <String, Track>{};
      for (final track in tracks) {
        unique.putIfAbsent(track.id, () => track);
      }
      final missing = (expected - tracks.length).clamp(0, expected);
      final typedName = nameInput.trim();
      final suggestedName = title
          .replaceAll(RegExp(r'[^\p{L}\p{N} _.\-@]', unicode: true), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .characters
          .take(32)
          .join()
          .trim();
      final validation = sanitizeHandleLocal(typedName.isEmpty ? suggestedName : typedName);
      if (typedName.isNotEmpty && !validation.ok) {
        messenger.showSnackBar(SnackBar(content: Text(validation.reason ?? 'Nome inválido.')));
        return;
      }
      final name = validation.ok ? validation.value : 'Importada';
      if (!context.mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Importar “$name”?'),
          content: Text([
            '${unique.length} faixas disponíveis.',
            if (missing > 0) '$missing itens da lista original não foram encontrados.',
            if (tracks.length > unique.length) 'Faixas repetidas serão mantidas uma vez.',
            if (link?.mayBePartial == true) 'O Spotify pode liberar só uma parte pelo link público. Para trazer todas as músicas do seu arquivo de playlists, use Escolher JSON.',
          ].join('\n\n')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Importar')),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      final playlist = await ref.read(playlistsProvider.notifier).create(
        name, description: description, tracks: unique.values.toList(),
      );
      if (!context.mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('${playlist.trackCount} faixas importadas em “${playlist.name}”.')));
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LocalPlaylistScreen(id: playlist.id)));
    } on FormatException catch (error) {
      if (!context.mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!context.mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(const SnackBar(content: Text('Não deu pra importar. Confira se a playlist está acessível e tente novamente.')));
    }
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, PlaylistRecord p) async {
    final colors = context.colors;
    final covers = ref.read(playlistCoversProvider);
    final localBytes = covers[p.id];
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: colors.bgElevated,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: Row(
                children: [
                  Artwork(
                    url: p.artwork,
                    localBytes: localBytes,
                    size: 46,
                    radius: 12,
                    icon: SolarIconsBold.playlist,
                    tone: colors.accent,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(sheetContext).textTheme.titleMedium),
                  ),
                ],
              ),
            ),
            const Divider(indent: 20, endIndent: 20),
            ListTile(
              leading: Icon(SolarIconsBold.gallery, size: 21, color: colors.textSecondary),
              title: Text(localBytes != null ? 'Trocar capa' : 'Escolher capa', style: const TextStyle(fontSize: 14.5)),
              onTap: () async {
                Navigator.pop(sheetContext);
                await _pickPlaylistCover(context, ref, p.id);
              },
            ),
            if (localBytes != null)
              ListTile(
                leading: Icon(SolarIconsBold.closeCircle, size: 21, color: colors.textSecondary),
                title: const Text('Remover capa personalizada', style: TextStyle(fontSize: 14.5)),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await ref.read(playlistCoversProvider.notifier).removeCover(p.id);
                },
              ),
            ListTile(
              leading: Icon(SolarIconsBold.pen2, size: 21, color: colors.textSecondary),
              title: const Text('Renomear', style: TextStyle(fontSize: 14.5)),
              onTap: () async {
                Navigator.pop(sheetContext);
                final name = await askValidatedPlaylistName(
                  context,
                  title: 'Renomear playlist',
                  initial: p.name,
                  actionLabel: 'Salvar',
                );
                if (name == null || name.isEmpty || name == p.name) return;
                await ref.read(playlistsProvider.notifier).rename(p.id, name);
              },
            ),
            ListTile(
              leading: Icon(SolarIconsBold.copy, size: 21, color: colors.textSecondary),
              title: const Text('Exportar como M3U', style: TextStyle(fontSize: 14.5)),
              onTap: () async {
                Navigator.pop(sheetContext);
                final full = await Api.instance.playlist(p.id);
                await Clipboard.setData(ClipboardData(text: _exportM3u(full)));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Playlist M3U copiada')));
                }
              },
            ),
            ListTile(
              leading: Icon(SolarIconsBold.playlist, size: 21, color: colors.textSecondary),
              title: const Text('Exportar como JSPF', style: TextStyle(fontSize: 14.5)),
              onTap: () async {
                Navigator.pop(sheetContext);
                final full = await Api.instance.playlist(p.id);
                await Clipboard.setData(ClipboardData(text: _exportJspf(full)));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Playlist JSPF copiada')));
                }
              },
            ),
            ListTile(
              leading: Icon(SolarIconsBold.documentText, size: 21, color: colors.textSecondary),
              title: const Text('Exportar como CSV', style: TextStyle(fontSize: 14.5)),
              onTap: () async {
                Navigator.pop(sheetContext);
                final full = await Api.instance.playlist(p.id);
                await Clipboard.setData(ClipboardData(text: _exportCsv(full)));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Playlist CSV copiada')));
                }
              },
            ),
            ListTile(
              leading: Icon(SolarIconsBold.link, size: 21, color: colors.textSecondary),
              title: const Text('Copiar link público', style: TextStyle(fontSize: 14.5)),
              onTap: () async {
                Navigator.pop(sheetContext);
                await Clipboard.setData(ClipboardData(text: Api.instance.playlistExportUrl(p.id)));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link da playlist copiado')));
                }
              },
            ),
            ListTile(
              leading: Icon(SolarIconsBold.trashBinMinimalistic, size: 21, color: colors.danger),
              title: Text('Excluir', style: TextStyle(fontSize: 14.5, color: colors.danger)),
              onTap: () async {
                Navigator.pop(sheetContext);
                 await _confirmDeletePlaylist(context, ref, p);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({
    required this.playlist,
    this.localCoverBytes,
    required this.cell,
    required this.accent,
    required this.onOpen,
    required this.onMenu,
    required this.onSecondaryTap,
  });

  final PlaylistRecord playlist;
  final Uint8List? localCoverBytes;
  final double cell;
  final Color accent;
  final VoidCallback onOpen;
  final VoidCallback onMenu;
  final ValueChanged<Offset> onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onOpen,
      onLongPress: onMenu,
      onSecondaryTapDown: (details) => onSecondaryTap(details.globalPosition),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Artwork(
            url: playlist.artwork,
            localBytes: localCoverBytes,
            size: cell,
            radius: 16,
            tone: accent,
            icon: SolarIconsBold.playlist,
          ),
          const SizedBox(height: 10),
          Text(
            playlist.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: colors.textPrimary),
          ),
          const SizedBox(height: 3),
          Text(
            '${playlist.trackCount} ${playlist.trackCount == 1 ? 'faixa' : 'faixas'}',
            style: TextStyle(fontSize: 12, color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------- downloads

class _DownloadsTab extends ConsumerWidget {
  const _DownloadsTab();

  void _playAll(WidgetRef ref, List<DownloadRecord> records, int index) {
    final tracks = [for (final d in records) d.track];
    ref.read(handlerProvider).load(
          tracks,
          start: index,
          urlFor: (t) => resolvePlaybackUrl(t, records),
        );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final downloads = ref.watch(downloadsProvider);
    if (downloads.isEmpty) {
      return const _Empty(
        icon: SolarIconsBold.downloadMinimalistic,
        title: 'Nenhum download local',
        subtitle: 'Toque em “Baixar” pra salvar músicas com capa e tags direto no aparelho.',
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 170),
      itemCount: downloads.length,
      itemBuilder: (_, i) {
        final d = downloads[i];
        final accent = ref.watch(accentProvider);
        final String status;
        final Color statusColor;
        switch (d.status) {
          case 'done':
            final sizeStr = d.fileSize != null ? formatBytes(d.fileSize) : 'Salvo';
            status = (d.displayPath ?? '').isNotEmpty ? '$sizeStr · ${d.displayPath}' : sizeStr;
            statusColor = colors.accentAlt;
          case 'error':
            status = d.error ?? 'Falhou';
            statusColor = colors.danger;
          case 'downloading':
            final pct = (d.progress * 100).round().clamp(1, 99);
            status = 'Baixando · $pct%';
            statusColor = accent;
          default:
            status = 'Na fila';
            statusColor = colors.textTertiary;
        }
        final inProgress = d.status == 'queued' || d.status == 'downloading';
        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _playAll(ref, downloads, i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Artwork(url: d.track.artwork, size: 44, radius: 11, tone: accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: colors.textPrimary),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: statusColor),
                      ),
                      if (d.status == 'downloading') ...[
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: d.progress.clamp(0.02, 1.0),
                            minHeight: 3,
                            color: accent,
                            backgroundColor: colors.stroke.withValues(alpha: 0.35),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (inProgress)
                  IconButton(
                    tooltip: 'Cancelar download',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(SolarIconsBold.closeCircle, size: 19, color: colors.textSecondary),
                    onPressed: () => ref.read(downloadsProvider.notifier).cancel(d.trackId),
                  )
                else ...[
                  if (d.status == 'error')
                    IconButton(
                      tooltip: 'Tentar novamente',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(SolarIconsBold.refresh, size: 18, color: accent),
                      onPressed: () => ref.read(downloadsProvider.notifier).retry(d.trackId),
                    ),
                  IconButton(
                    tooltip: 'Remover do aparelho',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(SolarIconsBold.trashBinMinimalistic, size: 19, color: colors.textTertiary),
                    onPressed: () => ref.read(downloadsProvider.notifier).remove(d.trackId),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

// ------------------------------------------- detalhe de playlist local

class LocalPlaylistScreen extends ConsumerWidget {
  const LocalPlaylistScreen({super.key, required this.id});
  final String id;

  void _play(WidgetRef ref, List<Track> tracks, int index) {
    if (tracks.isEmpty) return;
    final downloads = ref.read(downloadsProvider);
    ref.read(handlerProvider).load(
          tracks,
          start: index,
          urlFor: (t) => resolvePlaybackUrl(t, downloads),
        );
    ref.read(recentProvider.notifier).push(tracks[index]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final data = ref.watch(localPlaylistProvider(id));
    return data.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Text('Não deu pra carregar a playlist.\n$e', textAlign: TextAlign.center, style: TextStyle(color: colors.textSecondary)),
        ),
      ),
      data: (playlist) {
        final tracks = playlist.tracks ?? const <Track>[];
        final localCover = ref.watch(playlistCoversProvider)[playlist.id];
        final coverUrl = playlist.artwork ?? (tracks.isNotEmpty ? tracks.first.artwork : null);
        final palette = ref.watch(currentPaletteProvider);
        final currentTrack = ref.watch(currentTrackProvider);
        final playing = ref.watch(isPlayingProvider);
        ref.watch(playerModeProvider);
        final handler = ref.watch(handlerProvider);
        final inThisList = currentTrack != null && tracks.any((t) => t.id == currentTrack.id);

        return CollectionHeroLayout(
          palette: palette,
          artworkUrl: coverUrl,
          localArtworkBytes: localCover,
          fallbackIcon: SolarIconsBold.playlist,
          title: playlist.name,
          subtitle: 'Sua playlist',
          meta: '${tracks.length} ${tracks.length == 1 ? 'faixa' : 'faixas'}',
          isPlayingWaves: playing,
          isCollectionPlaying: inThisList && playing,
          shuffleActive: handler.shuffle,
          onPlayPause: tracks.isEmpty
              ? null
              : () {
                  if (inThisList) {
                    playing ? handler.pause() : handler.play();
                  } else {
                    _play(ref, tracks, 0);
                  }
                },
          onShuffle: tracks.isEmpty
              ? null
              : () {
                  if (!handler.shuffle) handler.toggleShuffle();
                  _play(ref, tracks, DateTime.now().millisecondsSinceEpoch % tracks.length);
                },
          trailingIcon: SolarIconsBold.pen2,
          trailingTooltip: 'Renomear',
          onTrailingTap: () async {
            final name = await askValidatedPlaylistName(
              context,
              title: 'Renomear playlist',
              initial: playlist.name,
              actionLabel: 'Salvar',
            );
            if (name == null || name.isEmpty || name == playlist.name) return;
            await ref.read(playlistsProvider.notifier).rename(playlist.id, name);
          },
          onMenuTap: () => _menu(context, ref, playlist),
          slivers: [
            if (tracks.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                  child: Text(
                    'Playlist vazia — adicione faixas pelo menu “…” de qualquer música.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13.5, color: colors.textSecondary),
                  ),
                ),
              ),
            SliverReorderableList(
              itemCount: tracks.length,
              onReorderItem: (oldIndex, newIndex) async {
                final reordered = List<Track>.from(tracks);
                final item = reordered.removeAt(oldIndex);
                reordered.insert(newIndex, item);
                await ref.read(playlistsProvider.notifier).reorder(
                      playlist.id,
                      [for (final t in reordered) t.id],
                    );
              },
              itemBuilder: (context, i) {
                final t = tracks[i];
                return Dismissible(
                  key: ValueKey('${playlist.id}:${t.id}'),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 26),
                    color: colors.danger.withValues(alpha: 0.22),
                    child: Icon(SolarIconsBold.trashBinMinimalistic, color: colors.danger),
                  ),
                  confirmDismiss: (_) async {
                    await ref.read(playlistsProvider.notifier).removeTrack(playlist.id, t.id);
                    return false;
                  },
                  child: Row(
                    children: [
                      Expanded(
                        child: TrackTile(
                          track: t,
                          queue: tracks,
                          index: i,
                          number: i + 1,
                          showArtwork: false,
                          compact: true,
                        ),
                      ),
                      ReorderableDragStartListener(
                        index: i,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Icon(SolarIconsBold.hamburgerMenu, size: 18, color: colors.textTertiary),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, PlaylistRecord playlist) async {
    final colors = context.colors;
    final hasCustomCover = ref.read(playlistCoversProvider).containsKey(playlist.id);
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: colors.bgElevated,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(SolarIconsBold.gallery, size: 21, color: colors.textSecondary),
              title: Text(hasCustomCover ? 'Trocar capa' : 'Escolher capa', style: const TextStyle(fontSize: 14.5)),
              onTap: () async {
                Navigator.pop(sheetContext);
                await _pickPlaylistCover(context, ref, playlist.id);
              },
            ),
            if (hasCustomCover)
              ListTile(
                leading: Icon(SolarIconsBold.closeCircle, size: 21, color: colors.textSecondary),
                title: const Text('Remover capa personalizada', style: TextStyle(fontSize: 14.5)),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await ref.read(playlistCoversProvider.notifier).removeCover(playlist.id);
                },
              ),
            ListTile(
              leading: Icon(SolarIconsBold.pen2, size: 21, color: colors.textSecondary),
              title: const Text('Renomear', style: TextStyle(fontSize: 14.5)),
              onTap: () async {
                Navigator.pop(sheetContext);
                final name = await askValidatedPlaylistName(
                  context,
                  title: 'Renomear playlist',
                  initial: playlist.name,
                  actionLabel: 'Salvar',
                );
                if (name == null || name.isEmpty || name == playlist.name) return;
                await ref.read(playlistsProvider.notifier).rename(playlist.id, name);
              },
            ),
            ListTile(
              leading: Icon(SolarIconsBold.copy, size: 21, color: colors.textSecondary),
              title: const Text('Exportar como M3U', style: TextStyle(fontSize: 14.5)),
              onTap: () async {
                Navigator.pop(sheetContext);
                final m3u = _exportM3u(playlist);
                await Clipboard.setData(ClipboardData(text: m3u));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Playlist M3U copiada')));
                }
              },
            ),
            ListTile(
              leading: Icon(SolarIconsBold.playlist, size: 21, color: colors.textSecondary),
              title: const Text('Exportar como JSPF', style: TextStyle(fontSize: 14.5)),
              onTap: () async {
                Navigator.pop(sheetContext);
                final jspf = _exportJspf(playlist);
                await Clipboard.setData(ClipboardData(text: jspf));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Playlist JSPF copiada')));
                }
              },
            ),
            ListTile(
              leading: Icon(SolarIconsBold.trashBinMinimalistic, size: 21, color: colors.danger),
              title: Text('Excluir playlist', style: TextStyle(fontSize: 14.5, color: colors.danger)),
              onTap: () async {
                Navigator.pop(sheetContext);
                 if (await _confirmDeletePlaylist(context, ref, playlist) && context.mounted) {
                   Navigator.maybePop(context);
                 }
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- auxiliares

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, required this.subtitle});
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(36, 0, 36, 120),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: colors.textTertiary),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(subtitle, style: TextStyle(fontSize: 13.5, color: colors.textSecondary), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

List<String> _parseImportedQueries(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return const [];
  if (trimmed.startsWith('{')) {
    try {
      final decoded = jsonDecode(trimmed);
      final tracks = (decoded as Map?)?['playlist']?['track'] as List?;
      if (tracks != null) {
        return [
          for (final item in tracks.whereType<Map>())
            '${item['creator'] ?? ''} ${item['title'] ?? ''}'.trim(),
        ].where((s) => s.isNotEmpty).toList();
      }
    } catch (_) {}
    return const [];
  }
  if (trimmed.startsWith('[')) return const [];
  final out = <String>[];
  for (final line in trimmed.split('\n')) {
    final l = line.trim();
    if (l.isEmpty) continue;
    if (l.startsWith('#EXTINF:')) {
      final idx = l.indexOf(',');
      if (idx >= 0 && idx + 1 < l.length) out.add(l.substring(idx + 1).trim());
      continue;
    }
    if (l.startsWith('#') || l.startsWith('http://') || l.startsWith('https://')) continue;
    if (l.toLowerCase().startsWith('title,artists')) continue;
    if (l.contains(',')) {
      final cols = l.split(',').map((c) => c.replaceAll('"', '').trim()).toList();
      if (cols.length >= 2) {
        final q = '${cols[1]} ${cols[0]}'.trim();
        if (q.isNotEmpty) {
          out.add(q);
          continue;
        }
      }
    }
    out.add(l);
  }
  return out;
}

String _exportCsv(PlaylistRecord p) {
  String esc(String v) => '"${v.replaceAll('"', '""')}"';
  final buf = StringBuffer()..writeln('title,artists,album,duration_ms,id');
  for (final t in p.tracks ?? const <Track>[]) {
    buf.writeln([
      esc(t.title),
      esc(t.artists.join('; ')),
      esc(t.album ?? ''),
      '${t.durationMs ?? ''}',
      esc(t.id),
    ].join(','));
  }
  return buf.toString().trim();
}

String _exportM3u(PlaylistRecord p) {
  final buf = StringBuffer()..writeln('#EXTM3U')..writeln('#PLAYLIST:${p.name}');
  for (final t in p.tracks ?? const <Track>[]) {
    final sec = ((t.durationMs ?? 0) / 1000).round();
    buf.writeln('#EXTINF:$sec,${t.artistLine} - ${t.title}');
    buf.writeln('resong://${t.id}');
  }
  return buf.toString().trim();
}

String _exportJspf(PlaylistRecord p) => const JsonEncoder.withIndent('  ').convert({
      'playlist': {
        'title': p.name,
        'track': [
          for (final t in p.tracks ?? const <Track>[])
            {
              'title': t.title,
              'creator': t.artistLine,
              if (t.album != null) 'album': t.album,
              if (t.durationMs != null) 'duration': t.durationMs,
            },
        ],
      },
    });

enum _PlaylistAction { cover, removeCover, rename, delete }

Future<void> showPlaylistContextMenu(
  BuildContext context,
  WidgetRef ref,
  PlaylistRecord playlist,
  Offset position,
) async {
  final overlay = Navigator.of(context, rootNavigator: true)
      .overlay!.context.findRenderObject()! as RenderBox;
  final local = overlay.globalToLocal(position);
  final action = await showMenu<_PlaylistAction>(
    context: context,
    useRootNavigator: true,
    position: RelativeRect.fromSize(local & Size.zero, overlay.size),
    items: [
      const PopupMenuItem(value: _PlaylistAction.cover, height: 36, child: Text('Trocar capa')),
      if (ref.read(playlistCoversProvider).containsKey(playlist.id))
        const PopupMenuItem(value: _PlaylistAction.removeCover, height: 36, child: Text('Remover capa')),
      const PopupMenuItem(value: _PlaylistAction.rename, height: 36, child: Text('Renomear')),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: _PlaylistAction.delete,
        height: 36,
        child: Text('Excluir playlist', style: TextStyle(color: context.colors.danger)),
      ),
    ],
  );
  if (!context.mounted || action == null) return;
  switch (action) {
    case _PlaylistAction.cover:
      await _pickPlaylistCover(context, ref, playlist.id);
    case _PlaylistAction.removeCover:
      await ref.read(playlistCoversProvider.notifier).removeCover(playlist.id);
    case _PlaylistAction.rename:
      final name = await askValidatedPlaylistName(
        context, title: 'Renomear playlist', initial: playlist.name, actionLabel: 'Salvar',
      );
      if (context.mounted && name != null && name.isNotEmpty && name != playlist.name) {
        await ref.read(playlistsProvider.notifier).rename(playlist.id, name);
      }
    case _PlaylistAction.delete:
      await _confirmDeletePlaylist(context, ref, playlist);
  }
}

Future<bool> _confirmDeletePlaylist(BuildContext context, WidgetRef ref, PlaylistRecord playlist) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Excluir playlist?'),
      content: Text('“${playlist.name}” será excluída. As faixas salvas em outros lugares não serão removidas.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancelar')),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text('Excluir', style: TextStyle(color: context.colors.danger)),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;
  await ref.read(playlistsProvider.notifier).remove(playlist.id);
  return true;
}

Future<void> _pickPlaylistCover(BuildContext context, WidgetRef ref, String playlistId) async {
  try {
    final picked = await FilePicker.pickFile(type: FileType.image);
    final bytes = picked == null ? null : await picked.readAsBytes();
    if (!context.mounted || bytes == null || bytes.isEmpty) return;
    final cropped = await editSquareImage(context, bytes);
    if (!context.mounted || cropped == null) return;
    final saved = await ref.read(playlistCoversProvider.notifier).setCover(playlistId, cropped);
    if (context.mounted && !saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Imagem acima do limite (512 KB). Tente uma menor.')),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não deu pra carregar a capa.')),
      );
    }
  }
}
