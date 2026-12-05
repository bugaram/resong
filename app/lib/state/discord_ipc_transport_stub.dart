import 'discord_ipc_channel.dart';

bool get supportsDiscordDesktopIpc => false;
int get discordProcessId => 0;

Future<DiscordIpcTransport> connectDiscordIpc() async =>
    throw UnsupportedError('Discord Desktop IPC is unavailable');
