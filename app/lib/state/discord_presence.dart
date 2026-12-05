import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import 'providers.dart';

enum DiscordLinkStatus { unavailable, disconnected, linked }

typedef DiscordTrackActivity = ({String title, String artist});

/// This is the platform contract. OAuth credentials and tokens never cross it.
class DiscordPresenceBridge {
  const DiscordPresenceBridge();
  static const _channel = MethodChannel('resong/discord_presence');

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

DiscordTrackActivity? discordTrackActivity(
  Track? track, {
  required bool playing,
  required AudioProcessingState processing,
}) {
  if (!playing || processing != AudioProcessingState.ready || track == null) {
    return null;
  }
  String clean(String value) =>
      value.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), ' ').trim();
  final title = clean(track.title);
  if (title.isEmpty) return null;
  return (title: title, artist: clean(track.artists.join(', ')));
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

final discordPresenceBridgeProvider =
    Provider((_) => const DiscordPresenceBridge());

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

final discordPresenceBindingProvider = Provider<void>((ref) {
  final publisher = DiscordPresencePublisher(
      ref.watch(discordPresenceBridgeProvider).publish);
  ref.listen(discordActivityProvider, (previous, activity) {
    if (activity == previous) return;
    unawaited(publisher.update(activity));
  }, fireImmediately: true);
});
