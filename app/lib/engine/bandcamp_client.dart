// language: Dart, file: lib/engine/bandcamp_client.dart, target: mobile + desktop, runtime: resong engine
import 'dart:convert';

import 'package:dio/dio.dart';

import 'engine_utils.dart';

typedef _PublicTrack = ({Map<String, dynamic> metadata, Uri media});

class BandcampClient {
  BandcampClient({Dio? dio}) : _dio = dio ?? engineDio;
  static final BandcampClient instance = BandcampClient();

  final Dio _dio;
  static final _pagePattern = RegExp(
    r'^https://[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.bandcamp\.com'
    r'/(?:track|album)/[a-z0-9][a-z0-9_-]*/?(?:[?#][^\s\\]*)?$',
    caseSensitive: false,
  );
  static const _nonArtistHosts = {
    'www',
    'api',
    'daily',
    'blog',
    'help',
    'support'
  };
  static final _mediaHostPattern = RegExp(
    r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+bcbits\.com$',
  );

  /// Aceita somente páginas HTTPS de faixas e álbuns de artistas no Bandcamp.
  Uri? parseUrl(String input) {
    final clean = input.trim();
    if (!_pagePattern.hasMatch(clean)) return null;
    final uri = Uri.tryParse(clean);
    if (uri == null || _nonArtistHosts.contains(uri.host.split('.').first)) {
      return null;
    }
    final kind = uri.pathSegments.first;
    if (kind != 'track' && kind != 'album') return null;
    final path = uri.path.endsWith('/')
        ? uri.path.substring(0, uri.path.length - 1)
        : uri.path;
    return Uri.https(uri.host, path);
  }

  /// O proxy pode usar esta mesma validação para qualquer URL de mídia.
  static bool isMediaUrl(Uri uri) =>
      uri.scheme == 'https' &&
      uri.authority == uri.host &&
      !uri.hasFragment &&
      _mediaHostPattern.hasMatch(uri.host) &&
      uri.path.startsWith('/stream/');

  /// Lista somente as faixas que expõem áudio no player público da página.
  Future<List<Map<String, dynamic>>> tracks(Uri uri) async {
    final page = parseUrl(uri.toString());
    if (page == null) return const [];
    final entries = await _readPage(page);
    return [for (final entry in entries) entry.metadata];
  }

  /// Reabre a página pública da faixa usando o ID salvo, sem guardar a URL assinada.
  Future<ResolvedStreamResult?> resolveStream(String id) async {
    if (!id.startsWith('bc:')) return null;
    final page = parseUrl('https://${id.substring(3)}');
    if (page == null || page.pathSegments.first != 'track' || id != _id(page)) {
      return null;
    }

    final cacheKey = 'stream:$id';
    final cached = engineCache.get<ResolvedStreamResult>(cacheKey);
    if (cached != null) return cached;
    final entries = await _readPage(page);
    if (entries.isEmpty) return null;

    const ttl = Duration(seconds: 30);
    final result = ResolvedStreamResult(
      kind: 'direct',
      url: entries.first.media.toString(),
      mime: 'audio/mpeg',
      expiresAtMs: DateTime.now().add(ttl).millisecondsSinceEpoch,
    );
    engineCache.set(cacheKey, result, ttl);
    return result;
  }

  static String _id(Uri track) => 'bc:${track.host}${track.path}';

  Future<List<_PublicTrack>> _readPage(Uri page) async {
    try {
      final response = await _dio.getUri<String>(
        page,
        options: Options(
          responseType: ResponseType.plain,
          followRedirects: false,
          headers: {'accept': 'text/html'},
        ),
      );
      final html = response.data;
      if (response.statusCode != 200 || html == null) return const [];
      final data = _readPlayerData(html);
      return data == null ? const [] : _publicTracks(page, data);
    } on DioException {
      return const [];
    } on FormatException {
      return const [];
    }
  }

  static final _scriptTags = RegExp(
    r'''<!--[\s\S]*?-->|<script(?=[\s>])((?:"[^"]*"|'[^']*'|[^"'<>])*)>[\s\S]*?</script\s*>''',
    caseSensitive: false,
  );
  static final _attributes = RegExp(
    r'''([^\s=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|[^\s]+))?''',
  );

  static Map? _readPlayerData(String html) {
    for (final tag in _scriptTags.allMatches(html)) {
      final attributes = tag.group(1);
      if (attributes == null) continue;
      for (final attr in _attributes.allMatches(attributes)) {
        if (attr.group(1)?.toLowerCase() != 'data-tralbum') continue;
        final value = attr.group(2) ?? attr.group(3);
        if (value == null) return null;
        final decoded = jsonDecode(_decodeAttribute(value));
        return decoded is Map ? decoded : null;
      }
    }
    return null;
  }

  static final _entities =
      RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|amp|quot|apos|lt|gt);');
  static const _namedEntities = {
    'amp': '&',
    'quot': '"',
    'apos': "'",
    'lt': '<',
    'gt': '>',
  };

  static String _decodeAttribute(String value) =>
      value.replaceAllMapped(_entities, (match) {
        final entity = match.group(1)!;
        if (!entity.startsWith('#')) return _namedEntities[entity]!;
        final hex = entity.startsWith('#x');
        final code =
            int.tryParse(entity.substring(hex ? 2 : 1), radix: hex ? 16 : 10);
        if (code == null ||
            code > 0x10ffff ||
            (code >= 0xd800 && code <= 0xdfff)) {
          return match.group(0)!;
        }
        return String.fromCharCode(code);
      });

  List<_PublicTrack> _publicTracks(Uri page, Map data) {
    final rows = data['trackinfo'];
    if (rows is! List) return const [];
    final rawCurrent = data['current'];
    final current = rawCurrent is Map ? rawCurrent : const {};
    if (_streamDisabled(current)) return const [];
    final albumPage = page.pathSegments.first == 'album';
    final album = _text(albumPage ? current['title'] : data['album_title']);
    final pageArt = _artwork(current['art_id']) ?? _artwork(data['art_id']);

    final entries = <_PublicTrack>[];
    final seen = <String>{};
    for (final row in rows.whereType<Map>()) {
      final title = _text(row['title']);
      final files = row['file'];
      if (title == null || files is! Map || _streamDisabled(row)) continue;
      final rawMedia = _text(files['mp3-128']);
      final media = rawMedia == null ? null : Uri.tryParse(rawMedia);
      if (media == null || !isMediaUrl(media)) continue;

      final link = _text(row['title_link']);
      final track = link == null
          ? (!albumPage &&
                  current['id'] != null &&
                  current['id'] == row['track_id']
              ? page
              : null)
          : parseUrl(link.startsWith('/') ? '${page.origin}$link' : link);
      if (track == null ||
          track.host != page.host ||
          track.pathSegments.first != 'track' ||
          (!albumPage && track != page)) {
        continue;
      }
      final id = _id(track);
      if (!seen.add(id)) continue;

      final artist = _text(row['artist']) ?? _text(data['artist']);
      final duration = row['duration'];
      final durationMs = duration is num ? duration.toDouble() * 1000 : null;
      entries.add((
        media: media,
        metadata: {
          'id': id,
          'source': 'bandcamp',
          'title': title,
          'artists': [if (artist != null) artist],
          if (album != null) 'album': album,
          'artwork': _artwork(row['art_id']) ?? pageArt,
          'duration_ms':
              durationMs != null && durationMs.isFinite && durationMs > 0
                  ? durationMs.round()
                  : null,
          'extra': {
            'permalink': track.toString(),
            'source_label': 'Bandcamp',
            'stream_scope': 'public',
            'allow_downloads': false,
          },
        },
      ));
    }
    return entries;
  }

  static bool _streamDisabled(Map data) =>
      data['streaming'] == false ||
      data['streaming'] == 0 ||
      data['is_streamable'] == false ||
      data['is_capped'] == true ||
      data['is_private'] == true ||
      data['private'] == true ||
      data['private'] == 1;

  static String? _text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  static String? _artwork(Object? id) => id is int && id > 0
      ? 'https://f4.bcbits.com/img/a${id.toString().padLeft(10, '0')}_16.jpg'
      : null;
}
