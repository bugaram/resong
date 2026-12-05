import 'package:flutter_test/flutter_test.dart';
import 'package:resong/core/models.dart';
import 'package:resong/core/playlist_link.dart';
import 'package:resong/core/recommendations.dart';

void main() {
  test('entende links de playlist YouTube, YouTube Music e Spotify', () {
    expect(
      PlaylistLink.parse(
              'https://music.youtube.com/playlist?list=PLabcdefghijkl&si=test')
          ?.providerId,
      'ytpl:PLabcdefghijkl',
    );
    expect(
      PlaylistLink.parse('https://youtu.be/dummy?list=PLabcdefghijkl')
          ?.providerId,
      'ytpl:PLabcdefghijkl',
    );
    final spotify = PlaylistLink.parse(
        'https://open.spotify.com/intl-pt/playlist/37i9dQZF1DXcBWIGoYBM5M?si=test');
    expect(spotify?.providerId, 'sp:playlist:37i9dQZF1DXcBWIGoYBM5M');
    expect(spotify?.mayBePartial, isTrue);
    expect(
        PlaylistLink.parse('https://youtube.com.invalid/?list=PLabcdefghijkl'),
        isNull);
    expect(
        PlaylistLink.parse(
            'https://open.spotify.com/track/37i9dQZF1DXcBWIGoYBM5M'),
        isNull);
    expect(PlaylistLink.parse('https://youtube.com/playlist?list=../../track'),
        isNull);
  });

  test('aceita link de playlist pública do SoundCloud e rejeita outros hosts',
      () {
    final link = PlaylistLink.parse(
        'https://m.soundcloud.com/artista/sets/lista?si=123');
    expect(link?.providerId, 'scpl:artista/sets/lista');
    expect(PlaylistLink.parse('https://soundcloud.com/artista/track'), isNull);
    expect(PlaylistLink.parse('https://soundcloud.com.evil/artista/sets/lista'),
        isNull);
  });

  test('recomendações mantêm crédito do artista e retiram versões duplicadas',
      () {
    const heard = Track(
        id: 'yt:a', source: 'ytmusic', title: 'Faixa 1', artists: ['Artista']);
    const duplicate = Track(
        id: 'sc:a',
        source: 'soundcloud',
        title: '  faixa 1 ',
        artists: ['artista']);
    const unrelated = Track(
        id: 'yt:b',
        source: 'ytmusic',
        title: 'Artista - cover',
        artists: ['Outro artista']);
    const unknown = Track(
        id: 'yt:c',
        source: 'ytmusic',
        title: 'Faixa 2',
        artists: ['Desconhecido']);
    const related = Track(
        id: 'yt:d', source: 'ytmusic', title: 'Faixa 3', artists: ['Artista']);
    const collaboration = Track(
        id: 'yt:e',
        source: 'ytmusic',
        title: 'Faixa 4',
        artists: ['Alguém', 'Artista']);
    final candidates = [
      heard,
      duplicate,
      unrelated,
      unknown,
      related,
      collaboration
    ];
    expect(
        selectRecommendations(candidates,
            exclude: [heard], artists: [' artista ']),
        [related, collaboration]);
    expect(
        selectRecommendations(candidates,
            exclude: [], artists: ['Desconhecido']),
        isEmpty);
    expect(selectRecommendations(candidates, exclude: [], limit: 2),
        [heard, unrelated]);
  });
}
