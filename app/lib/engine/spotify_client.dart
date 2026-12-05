// language: Dart, file: lib/engine/spotify_client.dart, target: mobile + desktop, runtime: resong engine
import 'dart:convert';

import 'package:dio/dio.dart';

import 'engine_utils.dart';

class SpotifyClient {
  SpotifyClient._();
  static final SpotifyClient instance = SpotifyClient._();

  ({String kind, String id})? parseUrl(String input) {
    final m = RegExp(
      r'(?:https?:\/\/open\.spotify\.com\/(?:intl-[a-z0-9-]+\/)?|spotify:)(track|album|artist|playlist)(?:\/|:)([A-Za-z0-9]+)',
      caseSensitive: false,
    ).firstMatch(input.trim());
    if (m == null) return null;
    return (kind: m.group(1)!.toLowerCase(), id: m.group(2)!);
  }

  Future<Map<String, dynamic>?> _fetchEmbed(String kind, String id) async {
    final key = 'spotify:embed:$kind:$id';
    final cached = engineCache.get<Map<String, dynamic>>(key);
    if (cached != null) return cached;
    try {
      final res = await engineDio.get<String>(
        'https://open.spotify.com/embed/$kind/${Uri.encodeComponent(id)}',
        options: Options(
          responseType: ResponseType.plain,
          headers: {'accept': 'text/html', 'accept-language': 'pt-BR,pt;q=0.9,en;q=0.8'},
        ),
      );
      final html = res.data;
      if (res.statusCode != 200 || html == null) return null;
      final marker = html.indexOf('id="__NEXT_DATA__"');
      if (marker < 0) return null;
      final start = html.indexOf('>', marker) + 1;
      final end = html.indexOf('</script>', start);
      if (start <= 0 || end <= start) return null;
      final payload = jsonDecode(html.substring(start, end)) as Map<String, dynamic>;
      final props = payload['props'] as Map?;
      final page = props?['pageProps'] as Map?;
      final state = page?['state'] as Map?;
      final data = state?['data'] as Map?;
      final entity = (data?['entity'] as Map?)?.cast<String, dynamic>();
      if (entity != null) engineCache.set(key, entity, const Duration(minutes: 15));
      return entity;
    } catch (_) {
      return null;
    }
  }

  String? _coverArt(Map<String, dynamic> embed) {
    final images = (embed['coverArt'] as Map?)?['sources'];
    if (images is! List || images.isEmpty) return null;
    final items = images.whereType<Map>().toList()
      ..sort((a, b) => ((b['width'] as num?)?.toInt() ?? 0).compareTo((a['width'] as num?)?.toInt() ?? 0));
    return items.firstOrNull?['url'] as String?;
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
      if (!uri.startsWith(trackPrefix) || uri.length == trackPrefix.length || title.isEmpty) continue;
      final id = uri.substring(trackPrefix.length);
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
    return {
      'id': 'sp:track:$id',
      'source': 'spotify',
      'title': title,
      'artists': _artists(embed['subtitle'] as String?),
      'artwork': art,
      'duration_ms': null,
      'explicit': false,
      'extra': {'source_label': 'Spotify'},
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
