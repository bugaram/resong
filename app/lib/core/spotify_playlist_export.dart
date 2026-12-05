import 'dart:convert';

import 'models.dart';

typedef SpotifyPlaylistExport = ({
  String name,
  String description,
  List<Track> tracks,
  int itemCount,
});

final _trackUri = RegExp(r'^spotify:track:([A-Za-z0-9]{22})$');

/// Reads only playlist music metadata from the Spotify account JSON export.
/// A null result denotes a different format, such as JSPF.
List<SpotifyPlaylistExport>? parseSpotifyPlaylistExport(String source) {
  final input = source.replaceFirst('\uFEFF', '').trim();
  if (!input.startsWith('{')) return null;
  final Object? data;
  try {
    data = jsonDecode(input);
  } on FormatException {
    return null;
  }
  if (data is! Map || data['playlists'] is! List) return null;
  final out = <SpotifyPlaylistExport>[];
  for (final playlist in (data['playlists'] as List).whereType<Map>()) {
    final name = _text(playlist['name']);
    final rows = playlist['items'];
    if (name.isEmpty || rows is! List) continue;
    final tracks = <Track>[];
    for (final row in rows.whereType<Map>()) {
      final raw = row['track'];
      if (raw is! Map) continue;
      final id = _trackUri.firstMatch(_text(raw['trackUri']))?.group(1);
      final title = _text(raw['trackName']);
      final artist = _text(raw['artistName']);
      final album = _text(raw['albumName']);
      if (id == null || title.isEmpty) continue;
      tracks.add(Track(
        id: 'sp:track:$id',
        source: 'spotify',
        title: title,
        artists: [if (artist.isNotEmpty) artist],
        album: album.isEmpty ? null : album,
        extra: const {'source_label': 'Spotify'},
      ));
    }
    out.add((
      name: name,
      description: _text(playlist['description']),
      tracks: tracks,
      itemCount: rows.length,
    ));
  }
  return out;
}

String _text(Object? value) => value is String ? value.trim() : '';
