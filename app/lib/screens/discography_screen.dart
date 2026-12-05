import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/discography.dart';
import '../core/theme.dart';
import '../state/library.dart';
import '../widgets/artwork.dart';
import 'search_screen.dart';

final _catalogArtists = FutureProvider.autoDispose
    .family<List<DiscographyArtist>, String>((ref, name) {
  return ref.watch(apiProvider).discographyArtists(name);
});

class DiscographyScreen extends ConsumerWidget {
  const DiscographyScreen({super.key, required this.artistName});
  final String artistName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists = ref.watch(_catalogArtists(artistName));
    return Scaffold(
      appBar: AppBar(
          title: Text('Discografia · $artistName',
              maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: artists.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => _CatalogMessage(
              'Não deu para consultar o MusicBrainz.',
              retry: () => ref.invalidate(_catalogArtists(artistName)),
            ),
            data: (results) {
              if (results.isEmpty) {
                return const _CatalogMessage(
                    'Nenhum artista encontrado no MusicBrainz.');
              }
              final exact = results
                  .where(
                    (item) =>
                        item.name.trim().toLowerCase() ==
                        artistName.trim().toLowerCase(),
                  )
                  .toList();
              if (exact.length == 1) {
                return _Releases(
                    key: ValueKey(exact.first.id), artist: exact.first);
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 144),
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(12, 8, 12, 10),
                    child: Text('Selecione o artista no MusicBrainz.'),
                  ),
                  for (final artist in exact.isEmpty ? results : exact)
                    ListTile(
                      title: Text(artist.name),
                      subtitle: Text([
                        if (artist.disambiguation.isNotEmpty)
                          artist.disambiguation,
                        if (artist.country.isNotEmpty) artist.country,
                      ].join(' · ')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () =>
                          Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: Text(artist.name)),
                          body: Center(
                              child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 680),
                            child: _Releases(artist: artist),
                          )),
                        ),
                      )),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Releases extends ConsumerStatefulWidget {
  const _Releases({super.key, required this.artist});
  final DiscographyArtist artist;

  @override
  ConsumerState<_Releases> createState() => _ReleasesState();
}

class _ReleasesState extends ConsumerState<_Releases> {
  final _items = <DiscographyRelease>[];
  int? _next = 0;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final offset = _next;
    if (_loading || offset == null) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final page = await ref
          .read(apiProvider)
          .discography(widget.artist.id, offset: offset);
      if (!mounted) return;
      setState(() {
        final ids = _items.map((item) => item.id).toSet();
        _items.addAll(page.releases.where((item) => ids.add(item.id)));
        _next = page.nextOffset;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openMusicBrainz(String id) async {
    final url = Uri.https('musicbrainz.org', '/release-group/$id');
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Não foi possível abrir o MusicBrainz.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) {
      if (_loading) return const Center(child: CircularProgressIndicator());
      if (_failed) {
        return _CatalogMessage('Não deu para carregar os lançamentos.',
            retry: _load);
      }
      if (_next == null) {
        return const _CatalogMessage('Nenhum lançamento catalogado.');
      }
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 150),
      itemCount: _items.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return const Padding(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Text(
                'Catálogo do MusicBrainz. Toque em um lançamento para buscá-lo nas fontes de áudio do resong.'),
          );
        }
        if (index > _items.length) {
          if (_loading) {
            return const Center(
                child: Padding(
              padding: EdgeInsets.all(12),
              child: CircularProgressIndicator(),
            ));
          }
          if (_next == null) return const SizedBox.shrink();
          return Center(
              child: TextButton(
            onPressed: _load,
            child: Text(
                _failed ? 'Tentar novamente' : 'Carregar mais lançamentos'),
          ));
        }
        final item = _items[index - 1];
        return ListTile(
          leading: Artwork(
            url:
                'https://coverartarchive.org/release-group/${item.id}/front-250',
            size: 44,
            radius: 8,
            tone: context.colors.accent,
          ),
          title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(
              [item.category, if (item.date.isNotEmpty) item.date].join(' · ')),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => SearchScreen(
                initialQuery: '${widget.artist.name} ${item.title}'),
          )),
          trailing: IconButton(
            tooltip: 'Ver no MusicBrainz',
            icon: const Icon(Icons.open_in_new, size: 19),
            onPressed: () => _openMusicBrainz(item.id),
          ),
        );
      },
    );
  }
}

class _CatalogMessage extends StatelessWidget {
  const _CatalogMessage(this.message, {this.retry});

  final String message;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(message, textAlign: TextAlign.center),
            if (retry != null)
              TextButton(
                  onPressed: retry, child: const Text('Tentar novamente')),
          ]),
        ),
      );
}
