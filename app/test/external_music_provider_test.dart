import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resong/core/external_music_provider.dart';
import 'package:resong/core/theme.dart';
import 'package:resong/screens/search_screen.dart';
import 'package:resong/state/library.dart';
import 'package:resong/state/player.dart';
import 'package:resong/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('recognizes music share URLs and keeps the track selection', () {
    final supported = {
      'https://music.amazon.com/albums/B084KP4NBH?trackAsin=B084KPC3Q7&ref=share':
          ExternalMusicProvider.amazon,
      'https://vk.com/music/playlist/-147845620_5_c09c1c34cdf7190efb':
          ExternalMusicProvider.vk,
      'https://vk.com/music?z=audio_playlist-147845620_5':
          ExternalMusicProvider.vk,
      'https://ok.ru/music/track/1234': ExternalMusicProvider.ok,
      'https://music.yandex.ru/album/419460/track/71263':
          ExternalMusicProvider.yandex,
      'https://music.yandex.ru/users/example/playlists/1030':
          ExternalMusicProvider.yandex,
    };
    for (final entry in supported.entries) {
      final result = parseExternalMusicLink(entry.key);
      expect(result?.provider, entry.value, reason: entry.key);
      expect(result?.uri.host, Uri.parse(entry.key).host);
    }
    expect(parseExternalMusicLink(supported.keys.first)?.uri.queryParameters,
        {'trackAsin': 'B084KPC3Q7'});
    expect(
        parseExternalMusicLink(supported.keys.elementAt(2))
            ?.uri
            .queryParameters,
        {'z': 'audio_playlist-147845620_5'});
  });

  test('rejects foreign hosts, nonmusic routes and unsafe link shapes', () {
    for (final url in [
      'http://ok.ru/music/track/1234',
      'https://ok.ru:8777/music/track/1234',
      'https://ok.ru.evil.test/music/track/1234',
      'https://music.amazon.com@evil.test/albums/B084KP4NBH',
      'https://evil.test@music.amazon.com/albums/B084KP4NBH',
      'https://vk.com/id1234',
      'https://ok.ru/profile/1234',
      'https://music.yandex.ru/album/419460/track/%2F71263',
      'https://music.amazon.com/albums/%2F%2Fevil.test',
    ]) {
      expect(parseExternalMusicLink(url), isNull, reason: url);
    }
  });

  test('uses a public search URL only for supported services', () {
    const query = 'AC/DC #1 & Brasil';
    expect(ExternalMusicProvider.amazon.destination(query).pathSegments,
        ['search', query]);
    expect(ExternalMusicProvider.yandex.destination(query).queryParameters,
        {'text': query});
    expect(ExternalMusicProvider.vk.destination(query).path, '/music');
    expect(ExternalMusicProvider.ok.destination(query).path, '/music');
  });

  testWidgets(
      'other services are listed and a pasted link bypasses local search',
      (tester) async {
    SharedPreferences.setMockInitialValues({'resong_wave_effects': false});
    await tester.pumpWidget(ProviderScope(
      overrides: [handlerProvider.overrideWithValue(ResongHandler())],
      child: MaterialApp(theme: AppTheme.black(), home: const SearchScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Outros serviços'));
    await tester.pumpAndSettle();
    for (final provider in ExternalMusicProvider.values) {
      expect(find.text(provider.label), findsOneWidget);
    }
    Navigator.of(tester.element(find.text('Outros serviços de música'))).pop();
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField), 'https://ok.ru/music/track/1234');
    await tester.pump(const Duration(milliseconds: 400));
    final container =
        ProviderScope.containerOf(tester.element(find.byType(SearchScreen)));
    expect(container.read(searchProvider).loading, isFalse);
    expect(container.read(searchProvider).results, isNull);
    expect(find.text('Abrir em OK.ru Música'), findsOneWidget);
  });
}
