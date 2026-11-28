// language: Dart, file: lib/engine/itunes_client.dart, target: mobile + desktop, runtime: resong engine
import 'engine_utils.dart';
import 'local_store.dart';

/// iTunes Search API: busca e preview de 30s sem chave nem OAuth.
class ITunesClient {
  ITunesClient._();
  static final ITunesClient instance = ITunesClient._();

  static const _api = 'https://itunes.apple.com';

  final Map<String, Map<String, dynamic>> _rawTracks = {};

  bool get isEnabled => LocalStore.instance.getSetting('provider.itunes.enabled') != 'false';

  Future<bool> setEnabled(bool enabled) async {
    await LocalStore.instance.setSetting(
      'provider.itunes.enabled',
      enabled ? 'true' : 'false',
    );
    return isEnabled;
  }

  Future<List<Map<String, dynamic>>> _lookup(String path, Map<String, Object> params) async {
    try {
      final res = await engineDio.get<dynamic>('$_api$path', queryParameters: params);
      if (res.statusCode != 200 || res.data is! Map) return const [];
      final rows = (res.data as Map).cast<String, dynamic>()['results'];
      if (rows is! List) return const [];
      return rows.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    } catch (_) {
      return const [];
    }
  }

  String? _artwork(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    return raw.replaceFirst(RegExp(r'\d+x\d+bb(?:\.jpg)?$'), '600x600bb.jpg');
  }

  Map<String, dynamic> _toTrack(Map<String, dynamic> raw) {
    final rawId = raw['trackId'];
    final id = rawId?.toString().trim() ?? '';
    final preview = raw['previewUrl'] as String?;
    final link = raw['trackViewUrl'] as String?;
    final result = <String, dynamic>{
      'id': 'it:$id',
      'source': 'itunes',
      'title': (raw['trackName'] as String? ?? '').trim(),
      'artists': [
        if ((raw['artistName'] as String? ?? '').trim().isNotEmpty)
          (raw['artistName'] as String).trim(),
      ],
      'album': (raw['collectionName'] as String?)?.trim(),
      'artwork': _artwork(raw['artworkUrl100'] as String?),
      'duration_ms': (raw['trackTimeMillis'] as num?)?.toInt(),
      'explicit': raw['explicitness'] == 'explicit',
      'extra': <String, dynamic>{
        'source_label': 'Apple Music',
        if (preview != null && preview.isNotEmpty) 'preview_url': preview,
        if (link != null && link.isNotEmpty) 'link': link,
        if ((raw['primaryGenreName'] as String? ?? '').isNotEmpty)
          'genre': raw['primaryGenreName'],
      },
    };
    _rawTracks['it:$id'] = raw;
    engineCache.set('itunes:track:$id', result, const Duration(minutes: 30));
    return result;
  }

  Future<List<Map<String, dynamic>>> search(String query, {int limit = 10}) async {
    if (!isEnabled) return const [];
    final clean = cleanMusicQuery(query);
    if (clean.isEmpty) return const [];
    final safeLimit = limit.clamp(1, 25);
    final key = 'itunes:search:${clean.toLowerCase()}:$safeLimit';
    final cached = engineCache.get<List<Map<String, dynamic>>>(key);
    if (cached != null) return cached;

    final rows = await _lookup(
      '/search',
      {
        'term': clean,
        'media': 'music',
        'entity': 'song',
        'limit': safeLimit,
      },
    );
    final tracks = <Map<String, dynamic>>[];
    for (final raw in rows) {
      if ((raw['trackId']?.toString() ?? '').isEmpty ||
          (raw['previewUrl'] as String? ?? '').isEmpty) {
        continue;
      }
      tracks.add(_toTrack(raw));
    }
    engineCache.set(key, tracks, const Duration(minutes: 12));
    return tracks;
  }

  Future<Map<String, dynamic>?> track(String id) async {
    final cached = engineCache.get<Map<String, dynamic>>('itunes:track:$id');
    if (cached != null) return cached;
    final rows = await _lookup('/lookup', {'id': id, 'entity': 'song', 'limit': 1});
    if (rows.isEmpty) return null;
    return _toTrack(rows.first);
  }

  Future<ResolvedStreamResult?> resolveStream(String id) async {
    final key = 'stream:it:$id';
    final cached = engineCache.get<ResolvedStreamResult>(key);
    if (cached != null && cached.expiresAtMs > DateTime.now().millisecondsSinceEpoch) {
      return cached;
    }
    final raw = _rawTracks['it:$id'] ??
        (await _lookup('/lookup', {'id': id, 'entity': 'song', 'limit': 1})).firstOrNull;
    final preview = raw?['previewUrl'] as String?;
    if (preview == null || preview.isEmpty) return null;

    registerAllowedHost(preview);
    final result = ResolvedStreamResult(
      kind: 'direct',
      url: preview,
      mime: 'audio/mp4',
      expiresAtMs: DateTime.now().millisecondsSinceEpoch + 6 * 3600 * 1000,
    );
    engineCache.set(key, result, const Duration(hours: 5));
    return result;
  }
}
