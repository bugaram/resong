import 'models.dart';

String _normalize(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

String? recommendationArtist(String value) {
  final key = _normalize(value);
  return const {'', 'desconhecido', 'unknown', 'unknown artist'}.contains(key)
      ? null
      : key;
}

List<Track> selectRecommendations(
  Iterable<Track> candidates, {
  required Iterable<Track> exclude,
  Iterable<String>? artists,
  Set<String> excludeIds = const {},
  int limit = 6,
}) {
  String key(Track track) {
    final artist =
        track.artists.map(recommendationArtist).whereType<String>().firstOrNull;
    return '${artist ?? ''}\u0000${_normalize(track.title)}';
  }

  final wanted = artists?.map(recommendationArtist).whereType<String>().toSet();
  final ids = {...excludeIds, for (final track in exclude) track.id};
  final keys = {for (final track in exclude) key(track)};
  return candidates
      .where((track) {
        if (track.title.trim().isEmpty || ids.contains(track.id)) return false;
        if (wanted != null &&
            !track.artists.map(recommendationArtist).any(wanted.contains)) {
          return false;
        }
        if (!keys.add(key(track))) return false;
        ids.add(track.id);
        return true;
      })
      .take(limit)
      .toList();
}
