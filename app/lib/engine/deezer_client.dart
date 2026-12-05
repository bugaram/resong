import 'package:dio/dio.dart';

import 'engine_utils.dart';
import 'local_store.dart';

typedef DeezerRequest = Future<Map<String, dynamic>?> Function(Uri uri);

/// Public catalog only. No preview or playback URLs are imported.
class DeezerClient {
  DeezerClient({DeezerRequest? request}) : _customRequest = request;
  static final instance = DeezerClient();
  static final _idPattern = RegExp(r'^[1-9][0-9]{0,17}$');
  final DeezerRequest? _customRequest;

  bool get isEnabled =>
      LocalStore.instance.getSetting('provider.deezer.enabled') != 'false';

  Future<void> setEnabled(bool enabled) =>
      LocalStore.instance.setSetting('provider.deezer.enabled', '$enabled');

  Future<Map<String, dynamic>?> _get(String path,
      [Map<String, String>? query]) async {
    final uri = Uri.https('api.deezer.com', path, query);
    final custom = _customRequest;
    final key = 'deezer:$uri';
    final cached =
        custom == null ? engineCache.get<Map<String, dynamic>>(key) : null;
    if (cached != null) return cached;
    try {
      final data = await (custom == null ? _http(uri) : custom(uri));
      if (data == null || data.containsKey('error')) return null;
      if (custom == null) {
        engineCache.set(key, data, const Duration(minutes: 10));
      }
      return data;
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> _http(Uri uri) async {
    final cancel = CancelToken();
    final result = await engineDio
        .getUri<Map<String, dynamic>>(
      uri,
      cancelToken: cancel,
      options: Options(
          followRedirects: false, headers: {'accept': 'application/json'}),
    )
        .timeout(const Duration(milliseconds: 1800), onTimeout: () {
      cancel.cancel('Deezer request timed out');
      throw StateError('Deezer request timed out');
    });
    return result.statusCode == 200 ? result.data : null;
  }

  Future<List<Map<String, dynamic>>> search(String query,
      {int limit = 6}) async {
    final term = query.trim();
    if (term.isEmpty || term.length > 250) return [];
    final count = limit.clamp(1, 10);
    final response =
        await _get('/search/track', {'q': term, 'limit': '$count'});
    return _tracks(response?['data']).take(count).toList();
  }

  Future<Map<String, dynamic>?> track(String id) async {
    if (!_idPattern.hasMatch(id)) return null;
    return _track(await _get('/track/$id'));
  }

  Future<Map<String, dynamic>?> album(String id) async {
    if (!_idPattern.hasMatch(id)) return null;
    final raw = await _get('/album/$id');
    final ref = _album(raw);
    if (ref == null || raw == null) return null;
    return {
      'album': ref,
      'tracks': _tracks(_map(raw['tracks'])?['data'], album: raw)
    };
  }

  Future<Map<String, dynamic>?> artist(String id) async {
    if (!_idPattern.hasMatch(id)) return null;
    final results = await Future.wait([
      _get('/artist/$id'),
      _get('/artist/$id/top', {'limit': '20'}),
      _get('/artist/$id/albums', {'limit': '12'}),
    ]);
    final raw = results.first;
    final name = _text(raw?['name']);
    if (name == null) return null;
    final tracks = _tracks(results[1]?['data']);
    final albums = _rows(results[2]?['data'])
        .map((row) => _album(row, fallbackArtist: name))
        .whereType<Map<String, dynamic>>()
        .toList();
    return {
      'artist': {
        'id': 'dz:artist:$id',
        'source': 'deezer',
        'name': name,
        'artwork': _art(raw, 'picture'),
      },
      'sections': [
        if (albums.isNotEmpty) {'title': 'Álbuns', 'albums': albums}
      ],
      'top_tracks': tracks,
      'all_tracks': tracks,
    };
  }

  static Map? _map(Object? raw) => raw is Map ? raw : null;
  static Iterable<Map> _rows(Object? raw) =>
      raw is List ? raw.whereType<Map>() : const [];
  static String? _text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  static String? _id(Object? value) {
    final id = value is int || value is String ? '$value' : '';
    return _idPattern.hasMatch(id) ? id : null;
  }

  static String? _art(Map? raw, String prefix) {
    for (final size in ['big', 'medium', 'xl']) {
      final value = _text(raw?['${prefix}_$size']);
      final uri = value == null ? null : Uri.tryParse(value);
      if (uri?.scheme == 'https' && uri?.host == 'cdn-images.dzcdn.net') {
        return value;
      }
    }
    return null;
  }

  static List<Map<String, dynamic>> _tracks(Object? raw, {Map? album}) =>
      _rows(raw)
          .map((row) => _track(row, album: album))
          .whereType<Map<String, dynamic>>()
          .toList();

  static Map<String, dynamic>? _track(Map? raw, {Map? album}) {
    final id = _id(raw?['id']);
    final title = _text(raw?['title']);
    final performer = _map(raw?['artist']);
    final name = _text(performer?['name']);
    if (raw == null || id == null || title == null || name == null) return null;
    final record = _map(raw['album']) ?? album;
    final seconds = raw['duration'];
    final isrc = _text(raw['isrc']);
    final artistId = _id(performer?['id']);
    final albumId = _id(record?['id']);
    return {
      'id': 'dz:track:$id',
      'source': 'deezer',
      'title': title,
      'artists': [name],
      'album': _text(record?['title']),
      'artwork': _art(record, 'cover'),
      'duration_ms': seconds is int && seconds > 0 ? seconds * 1000 : null,
      'explicit': raw['explicit_lyrics'] == true,
      'extra': {
        'source_label': 'Deezer',
        if (isrc != null) 'isrc': isrc,
        if (artistId != null) 'catalog_artist_id': 'dz:artist:$artistId',
        if (albumId != null) 'catalog_album_id': 'dz:album:$albumId',
      },
    };
  }

  static Map<String, dynamic>? _album(Map? raw, {String? fallbackArtist}) {
    final id = _id(raw?['id']);
    final title = _text(raw?['title']);
    if (raw == null || id == null || title == null) return null;
    final artist = _text(_map(raw['artist'])?['name']) ?? fallbackArtist;
    final date = _text(raw['release_date']);
    return {
      'id': 'dz:album:$id',
      'source': 'deezer',
      'title': title,
      'artists': [if (artist != null) artist],
      'artwork': _art(raw, 'cover'),
      'year': date == null ? null : DateTime.tryParse(date)?.year,
      'track_count': raw['nb_tracks'] is int ? raw['nb_tracks'] : null,
    };
  }
}
