import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resong/core/models.dart';
import 'package:resong/engine/bandcamp_client.dart';
import 'package:resong/engine/engine_utils.dart';
import 'package:resong/engine/stream_resolver.dart';

const _origin = 'https://fixture-artist.bandcamp.com';
const _media = 'https://t4.bcbits.com/stream/sample/mp3-128?signed=yes&token=1';
const _track = <String, dynamic>{
  'track_id': 12,
  'title': 'A & B',
  'title_link': '/track/a-and-b',
  'duration': 42.125,
  'file': {'mp3-128': _media},
};

String _page(List<Object?> rows, {Map<String, dynamic>? current}) {
  final data = jsonEncode({
    'artist': 'Example "Artist"',
    'current': current ?? {'title': 'Example Album', 'art_id': 123456789},
    'trackinfo': rows,
  });
  final encoded = data
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
  return '<!-- <script data-tralbum="ignore"></script> -->'
      '<script data-test="not data-tralbum" data-tralbum="$encoded"></script>';
}

void main() {
  final requests = <RequestOptions>[];
  final pages = <String, ({int status, String data})>{};
  late BandcampClient client;

  setUp(() {
    pages.clear();
    requests.clear();
    engineCache.deletePrefix('stream:bc:');
    final dio = Dio();
    addTearDown(dio.close);
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      requests.add(request);
      final page = pages[request.uri.path];
      handler.resolve(Response<String>(
        requestOptions: request,
        statusCode: page?.status ?? 404,
        data: page?.data,
      ));
    }));
    client = BandcampClient(dio: dio);
  });

  test('validates the artist page before requesting it', () async {
    expect(
      client.parseUrl(
          ' https://Fixture-Artist.BANDCAMP.COM/track/a-and-b/?x=1#track '),
      Uri.parse('$_origin/track/a-and-b'),
    );
    for (final invalid in [
      'http://fixture-artist.bandcamp.com/track/a',
      'https://bandcamp.com/track/a',
      'https://www.bandcamp.com/track/a',
      'https://fixture-artist.bandcamp.com.evil.example/track/a',
      'https://evilfixture-artist-bandcamp.com/track/a',
      'https://a.fixture-artist.bandcamp.com/track/a',
      'https://fixture-artist.bandcamp.com:8443/track/a',
      'https://user@fixture-artist.bandcamp.com/track/a',
      'https://fixture-artist.bandcamp.com./track/a',
      '$_origin/releases',
      '$_origin/track/a/extra',
      '$_origin/track/a%2fb',
      '$_origin/album/../track/a',
    ]) {
      expect(client.parseUrl(invalid), isNull, reason: invalid);
    }
    expect(await client.tracks(Uri.parse('https://evil.example/track/a')),
        isEmpty);
    expect(await client.resolveStream('bc:evil.example/track/a'), isNull);
    expect(
        await client
            .resolveStream('bc:fixture-artist.bandcamp.com/album/example'),
        isNull);
    expect(requests, isEmpty);
  });

  test('lists eligible album tracks in page order without leaking stream URLs',
      () async {
    pages['/album/example'] = (
      status: 200,
      data: _page([
        _track,
        {..._track, 'title': 'Duplicate'},
        {
          ..._track,
          'title_link': '/track/paid',
          'file': null,
          'downloadable': true
        },
        {..._track, 'title_link': '/track/capped', 'is_capped': true},
        {..._track, 'title_link': '/track/disabled', 'streaming': 0},
        {..._track, 'title_link': 'https://other.bandcamp.com/track/a'},
        {
          ..._track,
          'title_link': '/track/unsafe',
          'file': {
            'mp3-128': 'https://t4.bcbits.com.evil.example/stream/sample'
          },
        },
        {
          ..._track,
          'title': 'Last',
          'title_link': '$_origin/track/last?from=album',
          'artist': 'Guest',
        },
      ]),
    );

    final result =
        await client.tracks(Uri.parse('$_origin/album/example?ref=1'));
    final tracks = result.map(Track.fromJson).toList();
    expect(tracks.map((track) => track.title), ['A & B', 'Last']);
    final first = tracks.first;
    expect(first.id, 'bc:fixture-artist.bandcamp.com/track/a-and-b');
    expect(first.source, 'bandcamp');
    expect(first.artists, ['Example "Artist"']);
    expect(first.album, 'Example Album');
    expect(first.durationMs, 42125);
    expect(first.artwork, 'https://f4.bcbits.com/img/a0123456789_16.jpg');
    expect(first.extra, {
      'permalink': '$_origin/track/a-and-b',
      'source_label': 'Bandcamp',
      'stream_scope': 'public',
      'allow_downloads': false,
    });
    expect(tracks.last.artists, ['Guest']);
    expect(jsonEncode(result), isNot(contains(_media)));
    expect(requests.single.uri, Uri.parse('$_origin/album/example'));
    expect(requests.single.followRedirects, isFalse);
  });

  test('resolves a saved ID from a track page and excludes sibling tracks',
      () async {
    const id = 'bc:fixture-artist.bandcamp.com/track/a-and-b';
    pages['/track/a-and-b'] = (
      status: 200,
      data: _page([
        {..._track, 'title_link': '/track/other'},
        _track,
      ], current: {
        'id': 12
      }),
    );

    final stream = await client.resolveStream(id);
    expect(stream?.url, _media);
    expect(stream?.mime, 'audio/mpeg');
    expect(stream?.kind, 'direct');
    final result = await client.tracks(Uri.parse('$_origin/track/a-and-b'));
    expect(result.single['id'], id);
    expect(requests.map((request) => request.uri.path),
        ['/track/a-and-b', '/track/a-and-b']);
  });

  test('returns no audio for a missing stream, challenge, or redirect',
      () async {
    final uri = Uri.parse('$_origin/track/a-and-b');
    const id = 'bc:fixture-artist.bandcamp.com/track/a-and-b';
    for (final page in [
      (
        status: 200,
        data: _page([
          {..._track, 'file': null}
        ])
      ),
      (status: 200, data: _page([_track], current: {'streaming': 0})),
      (status: 200, data: _page([_track], current: {'private': 1})),
      (status: 200, data: '<title>Client Challenge</title>'),
      (status: 200, data: '<script data-tralbum="invalid"></script>'),
      (status: 302, data: _page([_track])),
    ]) {
      pages[uri.path] = page;
      expect(await client.tracks(uri), isEmpty);
      expect(await client.resolveStream(id), isNull);
    }
  });

  test('accepts only HTTPS stream URLs on the Bandcamp CDN', () {
    expect(BandcampClient.isMediaUrl(Uri.parse(_media)), isTrue);
    for (final invalid in [
      'http://t4.bcbits.com/stream/sample',
      'https://t4.bcbits.com:8443/stream/sample',
      'https://user@t4.bcbits.com/stream/sample',
      'https://t4.bcbits.com.evil.example/stream/sample',
      'https://fakebcbits.com/stream/sample',
      'https://t4.bcbits.com/img/sample',
    ]) {
      expect(BandcampClient.isMediaUrl(Uri.parse(invalid)), isFalse,
          reason: invalid);
    }
  });

  test('blocks both local download resolution paths before playback', () async {
    const id = 'bc:fixture-artist.bandcamp.com/track/a-and-b';
    final resolver = StreamResolver.instance;
    final denied = throwsA(
      isA<ResolveException>()
          .having((error) => error.status, 'status', 403)
          .having((error) => error.code, 'code', 'download_disabled'),
    );
    await expectLater(resolver.resolveStream(id, forDownload: true), denied);
    await expectLater(resolver.resolveStream(id, progressive: true), denied);
  });
}
