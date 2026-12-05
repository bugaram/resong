import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resong/engine/genius_lyrics_client.dart';

const _song = 'https://genius.com/The-example-quiet-hours-lyrics';
const _page = '''
<head><link rel="canonical" href="$_song"></head>
<body>
  <p>Outside the lyrics</p>
  <div hidden><div data-lyrics-container="true">Hidden container</div></div>
  <div data-lyrics-container="true">
    <div data-exclude-from-selection="true">Contributors and translations</div>
    [Verse]<br>Night &amp; day, <a href="/annotation">side by side</a>
    <script>hidden JSON</script><span aria-hidden="true">hidden widget</span>
    <br>Here&#x2019;s the dawn
    <aside>You might also like</aside>
  </div>
  <div data-lyrics-container="true">[Outro]<br>We go home</div>
</body>
''';

Map<String, Object> _hit({
  String title = 'Quiet Hours',
  String artist = 'The Example',
  String url = _song,
  String lyricsState = 'complete',
}) =>
    {
      'type': 'song',
      'result': {
        'title': title,
        'primary_artist_names': artist,
        'url': url,
        'hidden': false,
        'instrumental': false,
        'lyrics_state': lyricsState,
      },
    };

class _Transport implements HttpClientAdapter {
  _Transport(this.hits, {this.page = _page, this.status = 200});

  final List<Map<String, Object>> hits;
  final String page;
  final int status;
  final requests = <RequestOptions>[];

  GeniusLyricsClient client() =>
      GeniusLyricsClient(dio: Dio()..httpClientAdapter = this);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.uri.path == '/api/search/song') {
      return ResponseBody.fromString(
        jsonEncode({
          'meta': {'status': 200},
          'response': {
            'sections': [
              {'type': 'song', 'hits': hits},
            ],
          },
        }),
        200,
        headers: {
          'content-type': ['application/json; charset=utf-8']
        },
      );
    }
    return ResponseBody.fromString(
      page,
      status,
      headers: {
        'content-type': ['text/html; charset=utf-8']
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('verifies both fields and extracts visible plain lyrics only', () async {
    final transport = _Transport([
      _hit(
          artist: 'Someone Else',
          url: 'https://genius.com/Someone-else-lyrics'),
      _hit(title: 'Quiet Hours (Live)', url: 'https://genius.com/Live-lyrics'),
      _hit(),
    ]);
    final result = await transport
        .client()
        .getPlainLyrics(track: 'quiet hours', artist: 'The\u00a0Example');

    expect(result,
        '[Verse]\nNight & day, side by side\nHere’s the dawn\n[Outro]\nWe go home');
    expect(transport.requests.map((request) => request.uri.path),
        ['/api/search/song', '/The-example-quiet-hours-lyrics']);
    expect(transport.requests.first.uri.queryParameters,
        {'q': 'quiet hours The Example'});
    for (final request in transport.requests) {
      expect(request.followRedirects, isFalse);
      expect(request.headers.containsKey('authorization'), isFalse);
      expect(request.headers.containsKey('cookie'), isFalse);
    }
  });

  test('skips missing artist, remapped editions and unsafe song URLs',
      () async {
    final transport = _Transport([_hit()]);
    final client = transport.client();
    expect(await client.getPlainLyrics(track: 'Quiet Hours'), isNull);
    expect(transport.requests, isEmpty);
    expect(
      await client.getPlainLyrics(
          track: 'Quiet Hours (Live)', artist: 'The Example'),
      isNull,
    );
    expect(transport.requests, hasLength(1));

    final unsafe =
        _Transport([_hit(url: 'https://genius.com.evil.test/A-lyrics')]);
    expect(
      await unsafe
          .client()
          .getPlainLyrics(track: 'Quiet Hours', artist: 'The Example'),
      isNull,
    );
    expect(unsafe.requests, hasLength(1));
  });

  test('rejects ambiguous or unpublished hits before requesting HTML',
      () async {
    for (final hits in [
      [_hit(), _hit(url: 'https://genius.com/Duplicate-lyrics')],
      [_hit(lyricsState: 'incomplete')],
    ]) {
      final transport = _Transport(hits);
      expect(
        await transport
            .client()
            .getPlainLyrics(track: 'Quiet Hours', artist: 'The Example'),
        isNull,
      );
      expect(transport.requests, hasLength(1));
    }
  });

  test('fails closed on challenges, page mismatches and unpublished HTML',
      () async {
    for (final transport in [
      _Transport([_hit()], status: 403),
      _Transport([_hit()],
          page: _page.replaceFirst(_song, 'https://genius.com/Other-lyrics')),
      _Transport([_hit()],
          page: '<link rel="canonical" href="$_song">'
              '<script type="application/json">{"lyrics":"Do not extract"}</script>'
              '<div data-lyrics-container="true">Sign in to view lyrics</div>'),
    ]) {
      expect(
        await transport
            .client()
            .getPlainLyrics(track: 'Quiet Hours', artist: 'The Example'),
        isNull,
      );
      expect(transport.requests, hasLength(2));
    }
  });

  test('provides an explicit browser search instead of an unverified song URL',
      () {
    final link = GeniusLyricsClient.externalSearchUri(
        track: 'Quiet Hours & Dawn', artist: 'The Example');
    expect(link?.host, 'genius.com');
    expect(link?.path, '/search');
    expect(link?.queryParameters, {'q': 'Quiet Hours & Dawn The Example'});
    expect(GeniusLyricsClient.externalSearchUri(track: 'Quiet Hours'), isNull);
  });
}
