import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'discord_ipc_channel.dart';

bool get supportsDiscordDesktopIpc => Platform.isWindows || Platform.isLinux;
int get discordProcessId => pid;

Future<DiscordIpcTransport> connectDiscordIpc() async {
  if (Platform.isWindows) return _WindowsPipe.connect();
  if (Platform.isLinux) return connectDiscordUnixSocket(Platform.environment);
  throw UnsupportedError('Discord Desktop IPC is unavailable on this platform');
}

Future<DiscordIpcTransport> connectDiscordUnixSocket(
  Map<String, String> environment,
) async {
  final roots = <String>{
    for (final name in ['XDG_RUNTIME_DIR', 'TMPDIR', 'TMP', 'TEMP'])
      if (environment[name] case final String path when path.startsWith('/'))
        path,
    '/tmp',
  };
  for (final root in roots) {
    for (final dir in [
      root,
      '$root/app/com.discordapp.Discord',
      '$root/snap.discord',
    ]) {
      for (var index = 0; index < 10; index++) {
        final path = '$dir/discord-ipc-$index';
        try {
          final socket = await Socket.connect(
            InternetAddress(path, type: InternetAddressType.unix),
            0,
            timeout: const Duration(milliseconds: 200),
          );
          return _UnixSocket(socket);
        } on SocketException {
          // Try the next Discord Desktop instance.
        } on ArgumentError {
          // The Unix socket path may exceed the OS length limit.
        }
      }
    }
  }
  throw const SocketException('Discord Desktop IPC socket not found');
}

class _UnixSocket implements DiscordIpcTransport {
  _UnixSocket(this._socket) {
    unawaited(_socket.done.then<void>((_) {}, onError: (Object _) {
      _socket.destroy();
    }));
  }

  final Socket _socket;

  @override
  Stream<Uint8List> get input => _socket;

  @override
  void send(Uint8List bytes) => _socket.add(bytes);

  @override
  void close() => unawaited(_close());

  Future<void> _close() async {
    try {
      // Give a final clear frame a chance to reach Discord.
      await _socket.close().timeout(const Duration(milliseconds: 200));
    } catch (_) {
      // The peer may already have disconnected.
    } finally {
      _socket.destroy();
    }
  }
}

typedef _PipeIoNative = Int32 Function(
  Pointer<Void>,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint32>,
  Pointer<Void>,
);
typedef _PipeIo = int Function(
  Pointer<Void>,
  Pointer<Uint8>,
  int,
  Pointer<Uint32>,
  Pointer<Void>,
);

class _WindowsPipe implements DiscordIpcTransport {
  _WindowsPipe(this._handle, this._buffer) {
    _poll = Timer.periodic(const Duration(milliseconds: 100), (_) => _read());
  }

  static final _kernel = DynamicLibrary.open('kernel32.dll');
  static final _processHeap = _kernel.lookupFunction<Pointer<Void> Function(),
      Pointer<Void> Function()>('GetProcessHeap')();
  static final _alloc = _kernel.lookupFunction<
      Pointer<Uint8> Function(Pointer<Void>, Uint32, IntPtr),
      Pointer<Uint8> Function(Pointer<Void>, int, int)>('HeapAlloc');
  static final _free = _kernel.lookupFunction<
      Int32 Function(Pointer<Void>, Uint32, Pointer<Uint8>),
      int Function(Pointer<Void>, int, Pointer<Uint8>)>('HeapFree');
  static final _open = _kernel.lookupFunction<
      Pointer<Void> Function(Pointer<Uint16>, Uint32, Uint32, Pointer<Void>,
          Uint32, Uint32, Pointer<Void>),
      Pointer<Void> Function(Pointer<Uint16>, int, int, Pointer<Void>, int, int,
          Pointer<Void>)>('CreateFileW');
  static final _setMode = _kernel.lookupFunction<
      Int32 Function(
          Pointer<Void>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>),
      int Function(Pointer<Void>, Pointer<Uint32>, Pointer<Uint32>,
          Pointer<Uint32>)>('SetNamedPipeHandleState');
  static final _close = _kernel.lookupFunction<Int32 Function(Pointer<Void>),
      int Function(Pointer<Void>)>('CloseHandle');
  static final _readFile =
      _kernel.lookupFunction<_PipeIoNative, _PipeIo>('ReadFile');
  static final _writeFile =
      _kernel.lookupFunction<_PipeIoNative, _PipeIo>('WriteFile');
  static final _peek = _kernel.lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Void>, Uint32, Pointer<Uint32>,
          Pointer<Uint32>, Pointer<Uint32>),
      int Function(Pointer<Void>, Pointer<Void>, int, Pointer<Uint32>,
          Pointer<Uint32>, Pointer<Uint32>)>('PeekNamedPipe');

  static const _chunkSize = 16 * 1024;
  static const _openExisting = 3;
  static const _genericReadWrite = 0xC0000000;
  static const _securityIdentification = 0x00110000; // Includes SQOS_PRESENT.
  static const _pipeNowait = 1; // Byte mode, nonblocking reads and writes.
  static final _invalidHandle = Pointer<Void>.fromAddress(-1);

  static _WindowsPipe connect() {
    final buffer = _alloc(_processHeap, 0, sizeOf<Uint32>() + _chunkSize);
    if (buffer == nullptr) throw const FileSystemException('HeapAlloc failed');
    for (var index = 0; index < 10; index++) {
      final path = r'\\.\pipe\discord-ipc-' '$index';
      buffer.cast<Uint16>().asTypedList(path.length + 1)
        ..setRange(0, path.length, path.codeUnits)
        ..[path.length] = 0;
      final handle = _open(buffer.cast(), _genericReadWrite, 0, nullptr,
          _openExisting, _securityIdentification, nullptr);
      if (handle == _invalidHandle) continue;
      final mode = buffer.cast<Uint32>()..value = _pipeNowait;
      if (_setMode(handle, mode, nullptr, nullptr) != 0) {
        return _WindowsPipe(handle, buffer);
      }
      _close(handle);
    }
    _free(_processHeap, 0, buffer);
    throw const FileSystemException('Discord Desktop named pipe not found');
  }

  final Pointer<Void> _handle;
  final Pointer<Uint8> _buffer;
  final _input = StreamController<Uint8List>();
  late final Timer _poll;
  bool _closed = false;

  Pointer<Uint32> get _count => _buffer.cast();
  Pointer<Uint8> get _data => _buffer + sizeOf<Uint32>();

  @override
  Stream<Uint8List> get input => _input.stream;

  void _read() {
    if (_peek(_handle, nullptr, 0, nullptr, _count, nullptr) == 0) {
      close();
      return;
    }
    final available = _count.value;
    if (available == 0) return;
    final length = available < _chunkSize ? available : _chunkSize;
    if (_readFile(_handle, _data, length, _count, nullptr) == 0) {
      close();
      return;
    }
    _input.add(Uint8List.fromList(_data.asTypedList(_count.value)));
  }

  @override
  void send(Uint8List bytes) {
    if (_closed) throw StateError('Discord Desktop named pipe is closed');
    for (var offset = 0; offset < bytes.length; offset += _chunkSize) {
      final remaining = bytes.length - offset;
      final length = remaining < _chunkSize ? remaining : _chunkSize;
      _data.asTypedList(length).setRange(0, length, bytes, offset);
      if (_writeFile(_handle, _data, length, _count, nullptr) == 0 ||
          _count.value != length) {
        throw const FileSystemException(
            'Discord Desktop named pipe write failed');
      }
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _poll.cancel();
    _close(_handle);
    _free(_processHeap, 0, _buffer);
    unawaited(_input.close());
  }
}
