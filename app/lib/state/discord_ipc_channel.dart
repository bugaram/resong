import 'dart:typed_data';

abstract interface class DiscordIpcTransport {
  Stream<Uint8List> get input;
  void send(Uint8List bytes);
  void close();
}
