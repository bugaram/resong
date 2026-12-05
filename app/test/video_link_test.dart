import 'package:flutter_test/flutter_test.dart';
import 'package:resong/core/models.dart';
import 'package:resong/core/video_link.dart';

void main() {
  const videoId = 'aB0_-cD1efG';

  test('accepts only bare YouTube video ID syntax', () {
    expect(parseYouTubeVideoId(videoId), videoId);
    expect(parseYouTubeVideoId('https://youtu.be/$videoId'), isNull);
    expect(parseYouTubeVideoId('$videoId\n'), isNull);
    expect(parseYouTubeVideoId('aB0_-cD1ef/'), isNull);
    expect(parseYouTubeVideoId(12345678901), isNull);
  });

  test('opens the explicit video ID directly even for another source', () {
    const track = Track(
      id: 'sp:track:123',
      source: 'spotify',
      title: '',
      extra: {'video_id': videoId},
    );

    final link = parseTrackVideoLink(track)!;
    expect(link.uri.toString(), 'https://www.youtube.com/watch?v=$videoId');
    expect(link.isSearch, isFalse);
    expect(link.label, 'Assistir no YouTube');
  });

  test('uses validated YouTube track IDs when extra is invalid or absent', () {
    const namespaced = Track(
      id: 'yt:$videoId',
      source: 'ytmusic',
      title: '',
      extra: {
        'video_id': ['unexpected'],
      },
    );
    const bare = Track(id: videoId, source: 'ytmusic', title: '');

    for (final track in [namespaced, bare]) {
      final link = parseTrackVideoLink(track)!;
      expect(link.isSearch, isFalse);
      expect(link.uri.queryParameters, {'v': videoId});
    }
  });

  test('other sources produce a labeled, encoded manual search', () {
    const track = Track(
      id: videoId,
      source: 'audius',
      title: ' 夜 & Dia? ',
      artists: ['  Björk  ', 'Desconhecido', 'Björk', '音楽'],
      extra: {'video_id': 'https://youtu.be/$videoId'},
    );

    final link = parseTrackVideoLink(track)!;
    expect(link.isSearch, isTrue);
    expect(link.label, 'Buscar vídeo no YouTube');
    expect(link.uri.scheme, 'https');
    expect(link.uri.host, 'www.youtube.com');
    expect(link.uri.path, '/results');
    expect(link.uri.queryParameters, {
      'search_query': 'Björk 音楽 夜 & Dia? videoclipe oficial',
    });
  });

  test('hides the action for invalid IDs and incomplete metadata', () {
    const tracks = [
      Track(
        id: 'yt:invalid',
        source: 'ytmusic',
        title: 'Music',
        artists: [' ', 'Artista desconhecido', '-'],
      ),
      Track(
        id: 'addon:source:track',
        source: 'addon',
        title: 'Sem   título',
        artists: ['Some Artist'],
      ),
      Track(id: 'spotify:track:123', source: 'spotify', title: 'Music'),
    ];

    for (final track in tracks) {
      expect(parseTrackVideoLink(track), isNull);
    }
  });
}
