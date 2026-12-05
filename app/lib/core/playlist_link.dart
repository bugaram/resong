class PlaylistLink {
  const PlaylistLink(this.providerId, {required this.mayBePartial});

  final String providerId;
  final bool mayBePartial;

  static PlaylistLink? parse(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort) {
      return null;
    }
    final host = uri.host.toLowerCase();
    if (const {
      'youtube.com',
      'www.youtube.com',
      'music.youtube.com',
      'm.youtube.com',
      'youtu.be'
    }.contains(host)) {
      final id = uri.queryParameters['list'];
      if (id != null && RegExp(r'^[A-Za-z0-9_-]{10,120}$').hasMatch(id)) {
        return PlaylistLink('ytpl:$id', mayBePartial: false);
      }
    }
    if (host == 'open.spotify.com') {
      final segments = uri.pathSegments
          .where((part) => part.isNotEmpty && !part.startsWith('intl-'))
          .toList();
      if (segments.length == 2 &&
          segments.first == 'playlist' &&
          RegExp(r'^[A-Za-z0-9]{22}$').hasMatch(segments.last)) {
        return PlaylistLink('sp:playlist:${segments.last}', mayBePartial: true);
      }
    }
    if (const {'soundcloud.com', 'www.soundcloud.com', 'm.soundcloud.com'}
        .contains(host)) {
      final parts = uri.pathSegments.where((part) => part.isNotEmpty).toList();
      if (parts.length == 3 &&
          parts[1] == 'sets' &&
          parts.every(
              (part) => RegExp(r'^[A-Za-z0-9_-]{1,160}$').hasMatch(part))) {
        return PlaylistLink('scpl:${parts.join('/')}', mayBePartial: false);
      }
    }
    return null;
  }
}
