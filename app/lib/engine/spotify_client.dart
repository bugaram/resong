// language: Dart, file: lib/engine/spotify_client.dart, target: mobile + desktop, runtime: resong engine
import 'dart:convert';

import 'package:dio/dio.dart';

import '../core/music_provider_link.dart';
import 'engine_utils.dart';

typedef SpotifyEmbedLoader = Future<Map<String, dynamic>?> Function(
    String kind, String id);

class SpotifyClient {
  SpotifyClient({SpotifyEmbedLoader? loadEmbed}) : _loadEmbed = loadEmbed;
  static final SpotifyClient instance = SpotifyClient();
  final SpotifyEmbedLoader? _loadEmbed;
  static final _idPattern = RegExp(r'^[A-Za-z0-9]{1,32}$');

  ({String kind, String id})? parseUrl(String input) {
    final link = parseMusicCatalogLink(input);
    if (link == null || link.provider != 'spotify') return null;
    return (kind: link.kind, id: link.id);
  }

  Future<Map<String, dynamic>?> _fetchEmbed(String kind, String id) async {
    if (!_idPattern.hasMatch(id)) return null;
    if (_loadEmbed case final loader?) return loader(kind, id);
    final key = 'spotify:embed:$kind:$id';
    final cached = engineCache.get<Map<String, dynamic>>(key);
    if (cached != null) return cached;
    try {
      final res = await engineDio.get<String>(
        'https://open.spotify.com/embed/$kind/${Uri.encodeComponent(id)}',
        options: Options(
          responseType: ResponseType.plain,
          headers: {
            'accept': 'text/html',
            'accept-language': 'pt-BR,pt;q=0.9,en;q=0.8'
          },
        ),
      );
      final html = res.data;
      if (res.statusCode != 200 || html == null) return null;
      final marker = html.indexOf('id="__NEXT_DATA__"');
      if (marker < 0) return null;
      final start = html.indexOf('>', marker) + 1;
      final end = html.indexOf('</script>', start);
      if (start <= 0 || end <= start) return null;
      final payload =
          jsonDecode(html.substring(start, end)) as Map<String, dynamic>;
      final props = payload['props'] as Map?;
      final page = props?['pageProps'] as Map?;
      final state = page?['state'] as Map?;
      final data = state?['data'] as Map?;
      final entity = (data?['entity'] as Map?)?.cast<String, dynamic>();
      if (entity != null) {
        engineCache.set(key, entity, const Duration(minutes: 15));
      }
      return entity;
    } catch (_) {
      return null;
    }
  }

  String? _coverArt(Map<String, dynamic> embed) {
    final covers = embed['coverArt'];
    final identity = embed['visualIdentity'];
    final images = covers is Map &&
            covers['sources'] is List &&
            (covers['sources'] as List).isNotEmpty
        ? covers['sources']
        : identity is Map
            ? identity['image']
            : null;
    if (images is! List || images.isEmpty) return null;
    int width(Map item) =>
        item['width'] is num ? (item['width'] as num).toInt() : 0;
    final items = images.whereType<Map>().toList()
      ..sort((a, b) => width(b).compareTo(width(a)));
    for (final item in items) {
      final url = item['url'];
      if (url is! String) continue;
      final uri = Uri.tryParse(url);
      if (uri != null &&
          uri.scheme == 'https' &&
          (uri.host.endsWith('.scdn.co') ||
              uri.host.endsWith('.spotifycdn.com'))) {
        return url;
      }
    }
    return null;
  }

  List<String> _artists(String? subtitle) => (subtitle ?? '')
      .replaceAll('\u00a0', ' ')
      .split(',')
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty)
      .toList();

  List<Map<String, dynamic>> _embedTracks(
    Map<String, dynamic> entity,
    String? artwork, [
    String? album,
  ]) {
    final list = (entity['trackList'] as List?) ?? const [];
    final tracks = <Map<String, dynamic>>[];
    const trackPrefix = 'spotify:track:';
    for (final item in list.whereType<Map>()) {
      final uri = item['uri'] as String? ?? '';
      final title = (item['title'] as String? ?? '').trim();
      if (!uri.startsWith(trackPrefix) ||
          uri.length == trackPrefix.length ||
          title.isEmpty) {
        continue;
      }
      final id = uri.substring(trackPrefix.length);
      if (!_idPattern.hasMatch(id)) continue;
      final duration = (item['duration'] as num?)?.toInt();
      tracks.add({
        'id': 'sp:track:$id',
        'source': 'spotify',
        'title': title,
        'artists': _artists(item['subtitle'] as String?),
        if (album != null) 'album': album,
        'artwork': artwork,
        'duration_ms': duration != null && duration > 0 ? duration : null,
        'explicit': item['isExplicit'] == true,
        'extra': {'source_label': 'Spotify'},
      });
    }
    return tracks;
  }

  Future<Map<String, dynamic>?> track(String id) async {
    final embed = await _fetchEmbed('track', id);
    if (embed == null) return null;
    final art = _coverArt(embed);
    final tracks = _embedTracks(embed, art);
    if (tracks.isNotEmpty) return tracks.first;
    final title = ((embed['title'] ?? embed['name']) as String? ?? '').trim();
    if (title.isEmpty) return null;
    final artists = embed['artists'];
    final entries =
        artists is List ? artists.whereType<Map>().toList() : const <Map>[];
    final names = [
      for (final artist in entries)
        if (artist['name'] case final String name when name.trim().isNotEmpty)
          name.trim(),
    ];
    final artistUri = entries.firstOrNull?['uri'];
    final mainArtist = artistUri is String ? parseUrl(artistUri) : null;
    final duration = embed['duration'];
    return {
      'id': 'sp:track:$id',
      'source': 'spotify',
      'title': title,
      'artists':
          names.isNotEmpty ? names : _artists(embed['subtitle'] as String?),
      'artwork': art,
      'duration_ms': duration is num && duration > 0 ? duration.toInt() : null,
      'explicit': embed['isExplicit'] == true,
      'extra': {
        'source_label': 'Spotify',
        if (mainArtist?.kind == 'artist') 'artist_id': mainArtist!.id,
      },
    };
  }

  Future<Map<String, dynamic>?> album(String id) async {
    final embed = await _fetchEmbed('album', id);
    if (embed == null) return null;
    final title = ((embed['name'] ?? embed['title']) as String? ?? '').trim();
    if (title.isEmpty) return null;
    final art = _coverArt(embed);
    final tracks = _embedTracks(embed, art, title);
    return {
      'album': {
        'id': 'sp:album:$id',
        'source': 'spotify',
        'title': title,
        'artists': _artists(embed['subtitle'] as String?),
        'artwork': art,
        'year': null,
        'track_count': tracks.length,
      },
      'tracks': tracks,
    };
  }

  Future<Map<String, dynamic>?> artist(String id) async {
    final embed = await _fetchEmbed('artist', id);
    if (embed == null) return null;
    final name = ((embed['name'] ?? embed['title']) as String? ?? '').trim();
    if (name.isEmpty) return null;
    final art = _coverArt(embed);
    final tracks = _embedTracks(embed, art);
    return {
      'artist': {
        'id': 'sp:artist:$id',
        'source': 'spotify',
        'name': name,
        'artwork': art,
        'subscribers': null,
      },
      'sections': const [],
      'top_tracks': tracks,
      'all_tracks': tracks,
    };
  }

  Future<Map<String, dynamic>?> playlist(String id) async {
    final embed = await _fetchEmbed('playlist', id);
    if (embed == null) return null;
    final title = ((embed['name'] ?? embed['title']) as String? ?? '').trim();
    if (title.isEmpty) return null;
    final art = _coverArt(embed);
    // O embed público pode expor apenas parte da playlist.
    final tracks = _embedTracks(embed, art);
    return {
      'playlist': {
        'id': 'sp:playlist:$id',
        'source': 'spotify',
        'title': title,
        'owner': embed['subtitle'],
        'artwork': art,
        'track_count': tracks.length,
      },
      'tracks': tracks,
    };
  }
}
