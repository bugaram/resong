import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:resong/state/discord_ipc_channel.dart';
import 'package:resong/state/discord_ipc_client.dart';
import 'package:resong/state/discord_presence.dart';

void main() {
  test('handshake fragmentado, PING/PONG, presença e limpeza', () async {
    final transport = _FakeTransport();
    final client = DiscordIpcClient(
      clientId: 'app-id',
      processId: 42,
      connect: () async => transport,
    );
    addTearDown(client.close);
    final publish = client.setActivity(discordDesktopPayload((
      track: (title: 'Minha faixa', artist: 'Meu artista'),
      album: 'Meu álbum',
      artwork: 'https://i.scdn.co/image/capa?access_token=nunca-enviar',
    )));
    expect(_decode(await transport.firstWrite.future), {
      'v': 1,
      'client_id': 'app-id',
    });
    final ready = _frame(1, '{"evt":"READY"}');
    transport.incoming.add(ready.sublist(0, 5));
    final ping = _frame(3, '{"nonce":"abc"}');
    transport.incoming.add(Uint8List.fromList([...ready.sublist(5), ...ping]));
    await publish;
    expect(
        ByteData.sublistView(transport.sent[1]).getUint32(0, Endian.little), 4);
    expect(_decode(transport.sent[1]), {'nonce': 'abc'});
    expect(_decode(transport.sent[2]), {
      'cmd': 'SET_ACTIVITY',
      'args': {
        'pid': 42,
        'activity': {
          'type': 2,
          'details': 'Minha faixa',
          'state': 'Meu artista',
          'assets': {
            'large_image': 'https://i.scdn.co/image/capa',
            'large_text': 'Meu álbum',
            'small_image': discordResongLogo,
            'small_text': 'resong',
          },
          'buttons': [
            {
              'label': 'Baixar resong',
              'url': 'https://github.com/bugaram/resong/releases/latest',
            },
          ],
        },
      },
      'nonce': '1',
    });
    await client.setActivity(null);
    expect(_decode(transport.sent.last)['args'], {'pid': 42, 'activity': null});
  });

  test('cancelar durante o handshake não envia atividade', () async {
    final transport = _FakeTransport();
    final client = DiscordIpcClient(
      clientId: 'app-id',
      processId: 42,
      connect: () async => transport,
    );
    final published =
        expectLater(client.setActivity({'type': 2}), throwsStateError);
    await transport.firstWrite.future;
    client.close();
    await published;
    expect(transport.sent, hasLength(1));
  });

  test('capa ausente ou privada usa a logo sem enviar a URL', () {
    for (final url in [
      null,
      'file:///C:/music/capa.png',
      'https://localhost/capa.png',
      'https://i.scdn.co.evil.test/capa.png',
      'https://user:password@i.scdn.co/image/capa',
      'https://i.scdn.co:8888/image/capa',
    ]) {
      final payload = discordDesktopPayload((
        track: (title: 'Faixa', artist: 'Artista'),
        album: null,
        artwork: url,
      ));
      expect(payload['assets'], {
        'large_image': discordResongLogo,
        'large_text': 'resong',
      });
    }
  });

  test('limita o texto em bytes sem quebrar o caractere', () {
    final payload = discordDesktopPayload((
      track: (title: '🎵' * 70, artist: 'Artista'),
      album: null,
      artwork: 'https://yt3.googleusercontent.com/crw=s512',
    ));
    final details = payload['details'] as String;
    expect(utf8.encode(details).length, 128);
    expect(details.runes.length, 32);
    expect((payload['assets'] as Map)['large_image'],
        'https://yt3.googleusercontent.com/crw=s512');
  });
}

Map<String, dynamic> _decode(Uint8List frame) =>
    jsonDecode(utf8.decode(frame.sublist(8))) as Map<String, dynamic>;

Uint8List _frame(int opcode, String message) {
  final body = utf8.encode(message);
  final data = Uint8List(8 + body.length)..setAll(8, body);
  ByteData.sublistView(data)
    ..setUint32(0, opcode, Endian.little)
    ..setUint32(4, body.length, Endian.little);
  return data;
}

class _FakeTransport implements DiscordIpcTransport {
  final incoming = StreamController<Uint8List>();
  final firstWrite = Completer<Uint8List>();
  final sent = <Uint8List>[];

  @override
  Stream<Uint8List> get input => incoming.stream;

  @override
  void send(Uint8List bytes) {
    sent.add(bytes);
    if (!firstWrite.isCompleted) firstWrite.complete(bytes);
  }

  @override
  void close() => unawaited(incoming.close());
}
