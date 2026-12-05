import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models.dart';

class TrackVideoLink {
  const TrackVideoLink._(this.uri, {required this.isSearch});

  final Uri uri;
  final bool isSearch;

  String get label =>
      isSearch ? 'Buscar vídeo no YouTube' : 'Assistir no YouTube';
}

final _youtubeVideoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
final _metadataCharacters = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _whitespace = RegExp(r'\s+');
const _missingMetadata = {
  'artista desconhecido',
  'desconhecido',
  'sem título',
  'unknown',
  'unknown artist',
  'unknown title',
  'untitled',
};

/// Validates a bare YouTube video ID from a field with known provenance.
String? parseYouTubeVideoId(Object? value) {
  if (value is! String || value.length != 11) return null;
  return _youtubeVideoId.hasMatch(value) ? value : null;
}

/// Returns a direct watch link when the ID is known, otherwise a manual search
/// if there is enough metadata to identify the track.
TrackVideoLink? parseTrackVideoLink(Track track) {
  final id = parseYouTubeVideoId(track.extra['video_id']) ??
      parseYouTubeVideoId(_youtubeTrackId(track));
  if (id != null) {
    return TrackVideoLink._(
      Uri.https('www.youtube.com', '/watch', {'v': id}),
      isSearch: false,
    );
  }

  final title = _searchTerm(track.title);
  final artists = track.artists.map(_searchTerm).whereType<String>().toSet();
  if (title == null || artists.isEmpty) return null;

  return TrackVideoLink._(
    Uri.https('www.youtube.com', '/results', {
      'search_query': '${artists.join(' ')} $title videoclipe oficial',
    }),
    isSearch: true,
  );
}

String? _youtubeTrackId(Track track) {
  if (track.id.startsWith('yt:')) return track.id.substring(3);
  if (track.source == 'ytmusic' || track.source == 'youtube') return track.id;
  return null;
}

String? _searchTerm(String value) {
  final term = value.trim().replaceAll(_whitespace, ' ');
  if (!_metadataCharacters.hasMatch(term) ||
      _missingMetadata.contains(term.toLowerCase())) {
    return null;
  }
  return term;
}

/// Opens the YouTube link externally and reports failures in the current UI.
Future<void> openTrackVideo(BuildContext context, Track track) async {
  final link = parseTrackVideoLink(track);
  if (link == null || !context.mounted) return;

  try {
    if (await launchUrl(link.uri, mode: LaunchMode.externalApplication)) return;
  } on Exception {
    // Some platforms throw instead of returning false when they cannot open it.
  }

  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    const SnackBar(content: Text('Não foi possível abrir o YouTube')),
  );
}
