typedef MusicCatalogLink = ({String provider, String kind, String id});

final _spotifyId = RegExp(r'^[A-Za-z0-9]{1,32}$');
final _deezerId = RegExp(r'^[1-9][0-9]{0,17}$');
const _spotifyKinds = {'track', 'album', 'artist', 'playlist'};
const _deezerKinds = {'track', 'album', 'artist'};

MusicCatalogLink? parseMusicCatalogLink(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null) return null;
  try {
    if (uri.scheme == 'spotify' && !uri.hasAuthority) {
      final parts = uri.path.split(':');
      if (parts.length == 2 &&
          _spotifyKinds.contains(parts[0]) &&
          _spotifyId.hasMatch(parts[1])) {
        return (provider: 'spotify', kind: parts[0], id: parts[1]);
      }
      return null;
    }
    if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.port != 443) {
      return null;
    }
    final segments = uri.pathSegments.where((part) => part.isNotEmpty).toList();
    if (segments.length == 3 &&
        RegExp(r'^(intl-)?[a-z]{2}(?:-[a-z]{2})?$').hasMatch(segments.first)) {
      segments.removeAt(0);
    }
    if (segments.length != 2) return null;
    final [kind, id] = segments;
    if (uri.host == 'open.spotify.com' &&
        _spotifyKinds.contains(kind) &&
        _spotifyId.hasMatch(id)) {
      return (provider: 'spotify', kind: kind, id: id);
    }
    if ((uri.host == 'www.deezer.com' || uri.host == 'deezer.com') &&
        _deezerKinds.contains(kind) &&
        _deezerId.hasMatch(id)) {
      return (provider: 'deezer', kind: kind, id: id);
    }
  } on FormatException {
    return null;
  }
  return null;
}

Uri catalogPageUri(MusicCatalogLink link) {
  final host =
      link.provider == 'spotify' ? 'open.spotify.com' : 'www.deezer.com';
  return Uri(
      scheme: 'https', host: host, pathSegments: ['', link.kind, link.id]);
}

Uri? musicCatalogTrackUri(String id) {
  if (id.startsWith('sp:track:') && _spotifyId.hasMatch(id.substring(9))) {
    return Uri.https('open.spotify.com', '/track/${id.substring(9)}');
  }
  if (id.startsWith('dz:track:') && _deezerId.hasMatch(id.substring(9))) {
    return Uri.https('www.deezer.com', '/track/${id.substring(9)}');
  }
  return null;
}

Uri spotifySearchUri(String query) => Uri(
    scheme: 'https',
    host: 'open.spotify.com',
    pathSegments: ['', 'search', query.trim()]);
