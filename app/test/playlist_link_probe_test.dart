import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resong/core/api.dart';
import 'package:resong/core/playlist_link.dart';
import 'package:resong/engine/local_engine_io.dart';

void main() {
  const enabled = bool.fromEnvironment('RES_TEST_LIVE_PLAYLISTS');

  setUpAll(() async {
    if (enabled) await LocalEngineServer.instance.start();
  });
  tearDownAll(() async {
    if (enabled) await LocalEngineServer.instance.stop();
  });

  const urls = {
    'YouTube':
        'https://www.youtube.com/playlist?list=PLWwAypAcFRgKFlxtLbn_u14zddtDJj3mk',
    'Spotify': 'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
    'SoundCloud':
        'https://soundcloud.com/chillhopdotcom/sets/chillhop-essentials-fall-2024',
  };
  for (final entry in urls.entries) {
    test('importação ao vivo: ${entry.key}', () async {
      final link = PlaylistLink.parse(entry.value)!;
      final result =
          await Api.instance.playlistRef(link.providerId, importAll: true);
      expect(result.ref.title, isNotEmpty);
      expect(
          result.tracks.length, greaterThan(entry.key == 'YouTube' ? 100 : 0));
      expect(
          result.tracks
              .every((track) => track.title.isNotEmpty && track.id.isNotEmpty),
          isTrue);
    }, skip: !enabled, timeout: const Timeout(Duration(minutes: 3)));
  }

  test('discografia ao vivo: consulta artista e primeira página MusicBrainz',
      () async {
    try {
      final artists = await Api.instance.discographyArtists('Queen');
      const id = '0383dadf-2a4e-4d10-a46a-e9e041da8eb3';
      expect(artists.any((artist) => artist.id == id), isTrue);
      final page = await Api.instance.discography(id);
      expect(page.releases, isNotEmpty);
      expect(page.nextOffset, greaterThan(0));
    } on DioException catch (error) {
      fail(
          'Discografia: ${error.response?.statusCode} ${error.response?.data ?? error.message}');
    }
  }, skip: !enabled, timeout: const Timeout(Duration(seconds: 45)));

  test('Bandcamp ao vivo: álbum público e trecho de áudio pelo motor',
      () async {
    final album = await Api.instance
        .search('https://c418.bandcamp.com/album/minecraft-volume-alpha');
    expect(album.tracks, isNotEmpty);
    final track = album.tracks.first;
    expect(track.source, 'bandcamp');
    expect(track.canDownload, isFalse);
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    final stream = await dio.get<List<int>>(
      Api.instance.streamUrl(track),
      options: Options(
          responseType: ResponseType.bytes, headers: {'range': 'bytes=0-4095'}),
    );
    expect(stream.statusCode, 206);
    expect(stream.data?.length, 4096);
  }, skip: !enabled, timeout: const Timeout(Duration(seconds: 45)));
}
