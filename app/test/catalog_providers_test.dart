import 'package:flutter_test/flutter_test.dart';
import 'package:resong/core/models.dart';
import 'package:resong/core/music_provider_link.dart';
import 'package:resong/engine/deezer_client.dart';
import 'package:resong/engine/spotify_client.dart';
import 'package:resong/engine/stream_resolver.dart';
import 'package:resong/screens/detail_screen.dart';

void main() {
  test('reconhece URLs e URIs de catálogo, mas não hosts ou caminhos parecidos',
      () {
    expect(
        SpotifyClient.instance.parseUrl(
          'https://open.spotify.com/intl-pt/track/Ab12?si=share',
        ),
        (kind: 'track', id: 'Ab12'));
    expect(SpotifyClient.instance.parseUrl('spotify:playlist:Ab12'),
        (kind: 'playlist', id: 'Ab12'));
    expect(parseMusicCatalogLink('https://www.deezer.com/br/album/42'),
        (provider: 'deezer', kind: 'album', id: '42'));
    for (final url in [
      'https://open.spotify.com.evil.example/track/Ab12',
      'https://open.spotify.com@evil.example/track/Ab12',
      'https://open.spotify.com:8443/track/Ab12',
      'https://open.spotify.com/track/Ab12/extra',
      'https://www.deezer.com/br/track/%2e%2e',
      'https://www.deezer.com/track/%2F42',
    ]) {
      expect(parseMusicCatalogLink(url), isNull, reason: url);
    }
    expect(musicCatalogTrackUri('sp:track:Ab12')!.host, 'open.spotify.com');
    expect(musicCatalogTrackUri('dz:track:42')!.host, 'www.deezer.com');
    expect(spotifySearchUri('AC/DC #1').pathSegments, ['search', 'AC/DC #1']);
  });

  test('Deezer normaliza a faixa sem enviar preview ao player', () async {
    final requested = <Uri>[];
    final client = DeezerClient(request: (uri) async {
      requested.add(uri);
      return {
        'data': [
          {
            'id': 42,
            'title': 'Faixa',
            'artist': {'id': 4, 'name': 'Artista'},
            'album': {'id': 7, 'title': 'Álbum'},
            'duration': 180,
            'isrc': 'EXAMPLE12345',
            'preview': 'https://example.com/short.mp3',
          },
          {'id': 43, 'title': 'Sem identificação do artista'},
        ],
      };
    });
    final rows = await client.search('Faixa & artista', limit: 50);
    expect(requested.single.host, 'api.deezer.com');
    expect(requested.single.queryParameters,
        {'q': 'Faixa & artista', 'limit': '10'});
    expect(rows.single.toString(), isNot(contains('short.mp3')));
    final track = Track.fromJson(rows.single);
    expect(track.id, 'dz:track:42');
    expect(track.durationMs, 180000);
    expect(track.extra['catalog_album_id'], 'dz:album:7');
    expect(DetailScreen.artistIdForTrack(track), 'dz:artist:4');
    expect(track.canDownload, isFalse);
    await expectLater(
      StreamResolver.instance.resolveStream(track.id, forDownload: true),
      throwsA(isA<ResolveException>()
          .having((e) => e.code, 'code', 'download_disabled')),
    );
  });

  test(
      'falhas do Deezer degradam para vazio e IDs inválidos não fazem requisição',
      () async {
    var calls = 0;
    final client = DeezerClient(request: (_) async {
      calls++;
      return {
        'error': {'type': 'QuotaException'}
      };
    });
    expect(await client.track('../../42'), isNull);
    expect(await client.search(''), isEmpty);
    expect(calls, 0);
    expect(await client.search('faixa'), isEmpty);
    expect(calls, 1);
  });

  const live = bool.fromEnvironment('RESONG_LIVE_CATALOG_TEST');
  test('Spotify usa o formato atual do embed para identificar artista e capa',
      () async {
    final client = SpotifyClient(
        loadEmbed: (kind, id) async => {
              'title': 'Never Gonna Give You Up',
              'artists': [
                {'name': 'Rick Astley', 'uri': 'spotify:artist:artist01'}
              ],
              'duration': 213573,
              'isExplicit': false,
              'visualIdentity': {
                'image': [
                  {'width': 300, 'url': 'https://i.scdn.co/image/test'},
                ],
              },
              'audioPreview': {'url': 'https://p.scdn.co/preview.mp3'},
            });
    final track = Track.fromJson((await client.track('song01'))!);
    expect(track.artists, ['Rick Astley']);
    expect(track.durationMs, 213573);
    expect(track.artwork, 'https://i.scdn.co/image/test');
    expect(DetailScreen.artistIdForTrack(track), 'sp:artist:artist01');
    expect(await client.track('../song01'), isNull);
  });

  test('consulta Deezer e Spotify reais sem pedir áudio', () async {
    final tracks = await DeezerClient.instance.search('Daft Punk');
    expect(tracks, isNotEmpty);
    final first = Track.fromJson(tracks.first);
    expect(await DeezerClient.instance.track(first.id.substring(9)), isNotNull);
    final spotify =
        await SpotifyClient.instance.track('4cOdK2wGLETKBW3PvgPWqT');
    expect(spotify?['title'], contains('Never Gonna Give You Up'));
    expect(spotify?['artists'], contains('Rick Astley'));
    expect(spotify?['duration_ms'], greaterThan(120000));
  }, skip: !live);
}
