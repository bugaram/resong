import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resong/core/discography.dart';
import 'package:resong/core/models.dart';
import 'package:resong/engine/musicbrainz_client.dart';
import 'package:resong/state/discord_presence.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bridge sem SDK fica indisponível e não tenta autorizar sozinho',
      () async {
    const bridge = DiscordPresenceBridge();
    expect(await bridge.status(), DiscordLinkStatus.unavailable);
  });

  test('canal Discord envia somente o payload de presença previsto', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('resong/discord_presence');
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'getStatus' ? 'linked' : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const bridge = DiscordPresenceBridge();
    expect(await bridge.status(), DiscordLinkStatus.linked);
    await bridge.publish((title: 'Faixa', artist: 'Artista'));
    await bridge.publish(null);
    expect(calls.map((call) => call.method),
        ['getStatus', 'setActivity', 'clearActivity']);
    expect(calls[1].arguments,
        {'type': 'listening', 'title': 'Faixa', 'artist': 'Artista'});
  });

  test('consulta do MusicBrainz escapa o nome e aceita somente IDs válidos',
      () {
    expect(MusicBrainzClient.artistQuery('A"B\\C'), r'artist:"A\"B\\C"');
    const id = '0383dadf-2a4e-4d10-a46a-e9e041da8eb3';
    final page = DiscographyPage.fromJson({
      'release-groups': [
        {
          'id': id,
          'title': 'Queen',
          'primary-type': 'Album',
          'first-release-date': '1973'
        },
        {'id': 'not-an-id', 'title': 'Inválido'},
      ],
      'next_offset': 50,
    });
    expect(page.releases.single.category, 'Álbum');
    expect(page.releases.single.id, id);
    expect(page.nextOffset, 50);
  });

  test('Discord só recebe título e artista da faixa efetivamente tocando', () {
    const track = Track(
      id: 'test',
      source: 'local',
      title: ' Faixa\n',
      artists: ['Artista'],
      extra: {'path': 'does-not-leave-the-app'},
    );
    DiscordTrackActivity? activity(
            bool playing, AudioProcessingState processing) =>
        discordTrackActivity(track, playing: playing, processing: processing);
    expect(activity(true, AudioProcessingState.ready),
        (title: 'Faixa', artist: 'Artista'));
    expect(activity(false, AudioProcessingState.ready), isNull);
    expect(activity(true, AudioProcessingState.loading), isNull);
    expect(activity(true, AudioProcessingState.completed), isNull);
  });

  test('pausa pendente substitui uma faixa que ainda não foi publicada',
      () async {
    final firstCall = Completer<void>();
    final firstStarted = Completer<void>();
    final calls = <DiscordTrackActivity?>[];
    final publisher = DiscordPresencePublisher((activity) async {
      calls.add(activity);
      if (calls.length == 1) {
        firstStarted.complete();
        await firstCall.future;
      }
    });
    final drain = publisher.update((title: 'Começo', artist: 'A'));
    await firstStarted.future;
    final skipped = publisher.update((title: 'Não publica', artist: 'B'));
    final cleared = publisher.update(null);
    firstCall.complete();
    await Future.wait([drain, skipped, cleared]);
    expect(calls, [(title: 'Começo', artist: 'A'), null]);
  });
}
