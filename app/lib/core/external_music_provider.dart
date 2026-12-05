enum ExternalMusicProvider {
  amazon('Amazon Music'),
  vk('VK Music'),
  ok('OK.ru Música'),
  yandex('Yandex Music');

  const ExternalMusicProvider(this.label);
  final String label;

  bool get supportsSearch => this == amazon || this == yandex;

  /// Native search where a public URL is available, otherwise the music home.
  Uri destination([String query = '']) {
    final text = query.trim();
    return switch (this) {
      amazon when text.isNotEmpty => Uri(
          scheme: 'https',
          host: 'music.amazon.com.br',
          pathSegments: ['', 'search', text]),
      amazon => Uri.https('music.amazon.com.br', '/'),
      vk => Uri.https('vk.com', '/music'),
      ok => Uri.https('ok.ru', '/music'),
      yandex when text.isNotEmpty =>
        Uri.https('music.yandex.ru', '/search', {'text': text}),
      yandex => Uri.https('music.yandex.ru', '/'),
    };
  }
}

typedef ExternalMusicLink = ({ExternalMusicProvider provider, Uri uri});

const _amazonHosts = {
  'music.amazon.com',
  'music.amazon.com.br',
  'music.amazon.co.uk',
  'music.amazon.de',
  'music.amazon.es',
  'music.amazon.fr',
  'music.amazon.it',
  'music.amazon.co.jp',
  'music.amazon.ca',
  'music.amazon.in',
  'music.amazon.com.mx',
  'music.amazon.com.au',
};
const _amazonCollections = {
  'tracks',
  'albums',
  'artists',
  'playlists',
  'user-playlists',
};
const _vkHosts = {'vk.com', 'vk.ru', 'm.vk.com', 'music.vk.com', 'music.vk.ru'};
const _okHosts = {'ok.ru', 'www.ok.ru', 'm.ok.ru'};
const _yandexHosts = {
  'music.yandex.ru',
  'music.yandex.com',
  'music.yandex.kz',
  'music.yandex.by',
  'music.yandex.uz',
};
final _slug = RegExp(r'^[\p{L}\p{N}_.-]{1,220}$', unicode: true);
final _numeric = RegExp(r'^[0-9]{1,18}$');
final _vkTrack = RegExp(r'^audio-?[0-9]+_[0-9]+$');
final _vkPlaylist = RegExp(r'^-?[0-9]+_[0-9]+(?:_[A-Za-z0-9]+)?$');

bool _safeSegment(String value) =>
    value != '.' && value != '..' && _slug.hasMatch(value);

ExternalMusicLink? parseExternalMusicLink(String raw) {
  final text = raw.trim();
  if (text.length > 1800 || RegExp(r'[\x00-\x20\x7F\\]').hasMatch(text)) {
    return null;
  }
  final uri = Uri.tryParse(text);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.port != 443 ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  try {
    final segments =
        uri.pathSegments.where((segment) => segment.isNotEmpty).toList();
    final host = uri.host;
    if (_amazonHosts.contains(host)) {
      if (segments.length == 2 &&
          _amazonCollections.contains(segments[0]) &&
          _safeSegment(segments[1])) {
        // Retain the track selection on album + trackAsin share links.
        final asin = uri.queryParameters['trackAsin'];
        return (
          provider: ExternalMusicProvider.amazon,
          uri: Uri.https(
              host,
              '/${segments.join('/')}',
              asin != null && RegExp(r'^[A-Z0-9]{10}$').hasMatch(asin)
                  ? {'trackAsin': asin}
                  : null)
        );
      }
    } else if (_vkHosts.contains(host)) {
      if (segments case ['music', 'playlist', final id]
          when _vkPlaylist.hasMatch(id)) {
        return (
          provider: ExternalMusicProvider.vk,
          uri: Uri.https(host, '/music/playlist/$id')
        );
      }
      if (segments case [final path]
          when path == 'music' || path == 'audio' || _vkTrack.hasMatch(path)) {
        final selection = uri.queryParameters['z'];
        final query = selection != null &&
                selection.startsWith('audio_playlist') &&
                _vkPlaylist
                    .hasMatch(selection.substring('audio_playlist'.length))
            ? {'z': selection}
            : null;
        return (
          provider: ExternalMusicProvider.vk,
          uri: Uri.https(host, '/$path', query)
        );
      }
    } else if (_okHosts.contains(host)) {
      if (segments case ['music']) {
        return (
          provider: ExternalMusicProvider.ok,
          uri: Uri.https(host, '/music')
        );
      }
      if (segments case ['music', final kind, final id]
          when const {'track', 'album', 'playlist', 'artist', 'group'}
                  .contains(kind) &&
              _safeSegment(id)) {
        return (
          provider: ExternalMusicProvider.ok,
          uri: Uri.https(host, '/music/$kind/$id')
        );
      }
    } else if (_yandexHosts.contains(host)) {
      final valid = switch (segments) {
        ['album', final album, 'track', final track] =>
          _numeric.hasMatch(album) && _numeric.hasMatch(track),
        [final kind, final id] when kind == 'album' || kind == 'artist' =>
          _numeric.hasMatch(id),
        ['playlists', final id] => _safeSegment(id),
        ['users', final name, 'playlists', final id] =>
          _safeSegment(name) && _numeric.hasMatch(id),
        _ => false,
      };
      if (valid) {
        return (
          provider: ExternalMusicProvider.yandex,
          uri: Uri.https(host, '/${segments.join('/')}')
        );
      }
    }
  } on FormatException {
    return null;
  }
  return null;
}
