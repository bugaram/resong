import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'discord_ipc_channel.dart';
import 'discord_ipc_transport_stub.dart'
    if (dart.library.io) 'discord_ipc_transport.dart';

class DiscordIpcClient {
  DiscordIpcClient({
    required this.clientId,
    required this.processId,
    this.connect = connectDiscordIpc,
    this.onDisconnected,
  });

  final String clientId;
  final int processId;
  final Future<DiscordIpcTransport> Function() connect;
  final void Function()? onDisconnected;
  static const _maxPayload = 64 * 1024;
  DiscordIpcTransport? _transport;
  StreamSubscription<Uint8List>? _subscription;
  Completer<void>? _ready;
  Future<void>? _connecting;
  Uint8List _remaining = Uint8List(0);
  int _nonce = 0;
  int _generation = 0;

  Future<void> _ensureConnected() async {
    if (_connecting case final active?) {
      await active;
      if (_transport != null) return;
    }
    if (_transport != null) return;
    final generation = _generation;
    final attempt = _open(generation);
    _connecting = attempt;
    try {
      await attempt;
    } finally {
      if (identical(_connecting, attempt)) _connecting = null;
    }
  }

  Future<void> _open(int generation) async {
    final transport = await connect();
    if (generation != _generation) {
      transport.close();
      throw StateError('Discord connection cancelled');
    }
    _transport = transport;
    final ready = _ready = Completer<void>();
    // Listen for failures before sending the first frame.
    final handshake = ready.future.timeout(const Duration(seconds: 3));
    _subscription = transport.input.listen(
      (chunk) {
        if (!identical(_transport, transport)) return;
        try {
          _consume(chunk);
        } catch (_) {
          _lost(transport);
        }
      },
      onError: (Object _) => _lost(transport),
      onDone: () => _lost(transport),
    );
    try {
      transport.send(_frame(
          0,
          utf8.encode(jsonEncode({
            'v': 1,
            'client_id': clientId,
          }))));
    } catch (_) {
      _lost(transport);
    }
    try {
      await handshake;
    } catch (_) {
      _lost(transport);
      rethrow;
    }
  }

  void _consume(Uint8List chunk) {
    final combined = Uint8List(_remaining.length + chunk.length)
      ..setAll(0, _remaining)
      ..setAll(_remaining.length, chunk);
    final bytes = ByteData.sublistView(combined);
    var offset = 0;
    while (combined.length - offset >= 8) {
      final op = bytes.getUint32(offset, Endian.little);
      final size = bytes.getUint32(offset + 4, Endian.little);
      if (size > _maxPayload) throw const FormatException('Invalid IPC frame');
      final end = offset + 8 + size;
      if (end > combined.length) break;
      final payload = Uint8List.sublistView(combined, offset + 8, end);
      if (op == 2) throw StateError('Discord closed the connection');
      if (op == 3) _transport?.send(_frame(4, payload));
      if (op == 1) {
        final message = jsonDecode(utf8.decode(payload));
        if (_ready case final ready? when !ready.isCompleted) {
          if (message is Map && message['evt'] == 'READY') {
            ready.complete();
          } else if (message is Map && message['evt'] == 'ERROR') {
            throw StateError('Discord rejected the handshake');
          }
        }
      }
      offset = end;
    }
    _remaining = Uint8List.sublistView(combined, offset);
  }

  Future<void> setActivity(Map<String, Object?>? activity) async {
    if (activity == null &&
        (_transport == null || _ready?.isCompleted != true)) {
      return;
    }
    if (activity != null) await _ensureConnected();
    final transport = _transport;
    if (transport == null) return;
    try {
      transport.send(_frame(
          1,
          utf8.encode(jsonEncode({
            'cmd': 'SET_ACTIVITY',
            'args': {'pid': processId, 'activity': activity},
            'nonce': '${++_nonce}',
          }))));
    } catch (_) {
      _lost(transport);
      rethrow;
    }
  }

  void _lost(DiscordIpcTransport transport) {
    if (!identical(_transport, transport)) return;
    close();
    onDisconnected?.call();
  }

  void close() {
    _generation++;
    _connecting = null;
    _remaining = Uint8List(0);
    final transport = _transport;
    _transport = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    if (_ready case final ready? when !ready.isCompleted) {
      ready.completeError(StateError('Discord connection closed'));
    }
    _ready = null;
    transport?.close();
  }

  static Uint8List _frame(int op, List<int> payload) {
    final result = Uint8List(8 + payload.length);
    ByteData.sublistView(result)
      ..setUint32(0, op, Endian.little)
      ..setUint32(4, payload.length, Endian.little);
    return result..setAll(8, payload);
  }
}
