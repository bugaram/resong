import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/models.dart';
import 'discord_ipc_client.dart';
import 'discord_ipc_transport_stub.dart'
    if (dart.library.io) 'discord_ipc_transport.dart';
import 'providers.dart';

enum DiscordLinkStatus { unavailable, disconnected, linked }

typedef DiscordTrackActivity = ({String title, String artist});
typedef DiscordDesktopActivity = ({
  DiscordTrackActivity track,
  String? album,
  String? artwork,
});

const discordResongLogo =
    'https://raw.githubusercontent.com/bugaram/resong/v0.2.4/app/linux/packaging/resong.png';

// Only known public music artwork CDNs. In particular, never share local
// paths, downloaded artwork, or arbitrary URLs supplied by an addon.
const _artworkDomains = [
  'ytimg.com',
  'googleusercontent.com',
  'ggpht.com',
  'sndcdn.com',
  'scdn.co',
  'spotifycdn.com',
  'dzcdn.net',
  'bcbits.com',
  'audius.co',
  'audiuscdn.com',
  'audius.network',
];
final _activityControls = RegExp(r'[\x00-\x1F\x7F]');

String _cleanActivityText(String value) =>
    value.replaceAll(_activityControls, ' ').trim();

String _discordText(String value) {
  final out = StringBuffer();
  var bytes = 0;
  for (final rune in _cleanActivityText(value).runes) {
    final length = rune <= 0x7f
        ? 1
        : rune <= 0x7ff
            ? 2
            : rune <= 0xffff
                ? 3
                : 4;
    if (bytes + length > 128) break;
    out.writeCharCode(rune);
    bytes += length;
  }
  return out.toString().trimRight();
}

String? discordPublicArtwork(String? raw) {
  if (raw == null) return null;
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.port != 443 ||
      uri.userInfo.isNotEmpty ||
      uri.path.isEmpty ||
      !_artworkDomains.any(
          (domain) => uri.host == domain || uri.host.endsWith('.$domain'))) {
    return null;
  }
  // Catalog covers have public paths. Don't pass parameters that could
  // contain login tokens, per-user tracking IDs, or temporary credentials.
  final cover = Uri(scheme: 'https', host: uri.host, path: uri.path).toString();
  return cover.length <= 256 ? cover : null;
}

Map<String, Object?> discordDesktopPayload(DiscordDesktopActivity activity) {
  final title = _discordText(activity.track.title);
  final artist = _discordText(activity.track.artist);
  final album = _discordText(activity.album ?? '');
  final artwork = discordPublicArtwork(activity.artwork);
  final details = title.runes.length < 2 ? 'Faixa: $title' : title;
  return {
    'type': 2,
    'details': details,
    if (artist.isNotEmpty)
      'state': artist.runes.length == 1 ? 'Artista: $artist' : artist,
    'assets': {
      'large_image': artwork ?? discordResongLogo,
      'large_text': artwork == null
          ? 'resong'
          : album.runes.length < 2
              ? details
              : album,
      if (artwork != null) ...{
        'small_image': discordResongLogo,
        'small_text': 'resong',
      },
    },
    'buttons': [
      {
        'label': 'Baixar resong',
        'url': 'https://github.com/bugaram/resong/releases/latest',
      },
    ],
  };
}

/// This is the platform contract. OAuth credentials and tokens never cross it.
class DiscordPresenceBridge {
  const DiscordPresenceBridge();
  static const _channel = MethodChannel('resong/discord_presence');
  bool get usesDesktopIpc => false;

  Future<DiscordLinkStatus> status() async {
    try {
      final status = await _channel.invokeMethod<String>('getStatus');
      return switch (status) {
        'linked' => DiscordLinkStatus.linked,
        'disconnected' => DiscordLinkStatus.disconnected,
        _ => DiscordLinkStatus.unavailable,
      };
    } on MissingPluginException {
      return DiscordLinkStatus.unavailable;
    }
  }

  Future<void> authorize() => _channel.invokeMethod<void>('authorize');
  Future<void> disconnect() => _channel.invokeMethod<void>('disconnect');

  Future<void> publish(DiscordTrackActivity? activity) => activity == null
      ? _channel.invokeMethod<void>('clearActivity')
      : _channel.invokeMethod<void>('setActivity', {
          'type': 'listening',
          'title': activity.title,
          'artist': activity.artist,
        });
}

class DesktopDiscordPresenceBridge extends DiscordPresenceBridge {
  DesktopDiscordPresenceBridge() {
    _client = DiscordIpcClient(
      clientId: '1578747038160519200',
      processId: discordProcessId,
      onDisconnected: _retry,
    );
  }

  static const _key = 'discord_desktop_presence_enabled';
  late final DiscordIpcClient _client;
  bool _enabled = false;
  bool _disposed = false;
  DiscordDesktopActivity? _latest;
  Timer? _timer;
  Future<void>? _sending;
  bool _dirty = false;

  @override
  bool get usesDesktopIpc => true;

  @override
  Future<DiscordLinkStatus> status() async {
    final prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(_key) ?? false;
    return _enabled ? DiscordLinkStatus.linked : DiscordLinkStatus.disconnected;
  }

  @override
  Future<void> authorize() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, true);
    if (!_disposed) _enabled = true;
  }

  @override
  Future<void> disconnect() async {
    _enabled = false;
    _latest = null;
    _timer?.cancel();
    _timer = null;
    final clear = _client.setActivity(null);
    _client.close();
    try {
      await clear;
    } catch (_) {
      // Closing an already-disconnected client still disables sharing.
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, false);
  }

  @override
  Future<void> publish(DiscordTrackActivity? activity) => publishDesktop(
        activity == null ? null : (track: activity, album: null, artwork: null),
      );

  Future<void> publishDesktop(DiscordDesktopActivity? activity) {
    if (!_enabled || _disposed) return Future.value();
    _latest = activity;
    if (activity == null) {
      _timer?.cancel();
      _timer = null;
    }
    _dirty = true;
    return _sending ??= Future<void>.microtask(_flush);
  }

  Future<void> _flush() async {
    try {
      while (_dirty && _enabled && !_disposed) {
        _dirty = false;
        final activity = _latest;
        try {
          await _client.setActivity(
            activity == null ? null : discordDesktopPayload(activity),
          );
        } catch (_) {
          _retry();
        }
      }
    } finally {
      _sending = null;
    }
  }

  void _retry() {
    if (!_enabled || _latest == null || _disposed || _timer != null) {
      return;
    }
    _timer = Timer(const Duration(seconds: 12), () {
      _timer = null;
      unawaited(publishDesktop(_latest));
    });
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _client.close();
  }
}

DiscordTrackActivity? discordTrackActivity(
  Track? track, {
  required bool playing,
  required AudioProcessingState processing,
}) {
  if (!playing || processing != AudioProcessingState.ready || track == null) {
    return null;
  }
  final title = _cleanActivityText(track.title);
  if (title.isEmpty) return null;
  return (title: title, artist: _cleanActivityText(track.artists.join(', ')));
}

/// Sends at most one update at a time; newer snapshots replace queued ones.
class DiscordPresencePublisher {
  DiscordPresencePublisher(this._publish);
  final Future<void> Function(DiscordTrackActivity?) _publish;
  DiscordTrackActivity? _pending;
  bool _dirty = false;
  Future<void>? _draining;

  Future<void> update(DiscordTrackActivity? activity) {
    _pending = activity;
    _dirty = true;
    return _draining ??= Future<void>.microtask(_drain);
  }

  Future<void> _drain() async {
    try {
      while (_dirty) {
        final activity = _pending;
        _dirty = false;
        try {
          await _publish(activity);
        } catch (_) {
          // An unavailable connection must not affect audio playback.
        }
      }
    } finally {
      _draining = null;
    }
  }
}

final discordPresenceBridgeProvider = Provider<DiscordPresenceBridge>((ref) {
  if (!supportsDiscordDesktopIpc) return const DiscordPresenceBridge();
  final bridge = DesktopDiscordPresenceBridge();
  ref.onDispose(bridge.dispose);
  return bridge;
});

final discordLinkProvider = FutureProvider<DiscordLinkStatus>((ref) {
  return ref.watch(discordPresenceBridgeProvider).status();
});

final discordActivityProvider = Provider<DiscordTrackActivity?>((ref) {
  if (ref.watch(discordLinkProvider).valueOrNull != DiscordLinkStatus.linked) {
    return null;
  }
  final state = ref.watch(playbackStateProvider).valueOrNull;
  return discordTrackActivity(
    ref.watch(currentTrackProvider),
    playing: state?.playing ?? false,
    processing: state?.processingState ?? AudioProcessingState.idle,
  );
});

final discordDesktopActivityProvider = Provider<DiscordDesktopActivity?>((ref) {
  final track = ref.watch(discordActivityProvider);
  if (track == null) return null;
  final nowPlaying = ref.watch(currentTrackProvider);
  return (track: track, album: nowPlaying?.album, artwork: nowPlaying?.artwork);
});

final discordPresenceBindingProvider = Provider<void>((ref) {
  final bridge = ref.watch(discordPresenceBridgeProvider);
  if (bridge is DesktopDiscordPresenceBridge) {
    ref.listen(discordDesktopActivityProvider, (previous, activity) {
      if (activity != previous) unawaited(bridge.publishDesktop(activity));
    }, fireImmediately: true);
    return;
  }
  final publisher = DiscordPresencePublisher(bridge.publish);
  ref.listen(discordActivityProvider, (previous, activity) {
    if (activity == previous) return;
    unawaited(publisher.update(activity));
  }, fireImmediately: true);
});
