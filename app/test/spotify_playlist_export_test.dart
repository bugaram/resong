import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:resong/core/spotify_playlist_export.dart';

void main() {
  test(
      'importa mais de 30 faixas pelo identificador e mantém a ordem do export',
      () {
    final items = List.generate(
        42,
        (index) => {
              'track': {
                'trackName': 'Faixa $index',
                'artistName': 'Artista',
                'albumName': 'Álbum',
                'trackUri':
                    'spotify:track:${index.toString().padLeft(22, '0')}',
              },
              'dateAdded': '2025-01-01',
            });
    final export = parseSpotifyPlaylistExport('\ufeff${jsonEncode({
          'playlists': [
            {
              'name': 'Minha playlist',
              'description': 'Descrição',
              'items': [
                ...items,
                {
                  'track': {
                    'trackName': 'Local',
                    'trackUri': 'spotify:local:local'
                  }
                },
                {
                  'episode': {'episodeName': 'Podcast'}
                },
              ]
            },
          ],
          'user': {'email': 'not-used@example.invalid'},
        })}')!;
    final playlist = export.single;
    expect(playlist.itemCount, 44);
    expect(playlist.description, 'Descrição');
    expect(playlist.tracks.length, 42);
    expect(playlist.tracks.first.title, 'Faixa 0');
    expect(playlist.tracks.last.title, 'Faixa 41');
    expect(playlist.tracks.last.id, 'sp:track:${'41'.padLeft(22, '0')}');
    expect(playlist.tracks.last.extra, {'source_label': 'Spotify'});
  });

  test('não interpreta outro arquivo JSON como playlist Spotify', () {
    expect(parseSpotifyPlaylistExport('{"playlist":{"track":[]}}'), isNull);
    expect(parseSpotifyPlaylistExport('{"playlists":[]}'), isEmpty);
    expect(parseSpotifyPlaylistExport('{"name":"Malformed"'), isNull);
  });
}
