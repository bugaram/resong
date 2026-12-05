import 'dart:convert';

import 'package:dio/dio.dart';

import 'engine_utils.dart';

/// Reads the public web playlist, including the current lockup-style renderer.
Future<Map<String, dynamic>?> youtubeWebPlaylist(String id) async {
  final url = 'https://www.youtube.com/playlist?list=$id';
  final response = await engineDio.get<String>(
    url,
    options: Options(responseType: ResponseType.plain),
  );
  final html = response.data ?? '';
  final initial =
      RegExp(r'var ytInitialData\s*=\s*(\{.*?\});\s*</script>', dotAll: true)
          .firstMatch(html)
          ?.group(1);
  if (initial == null) return null;
  final data = jsonDecode(initial) as Map<String, dynamic>;
  final metadata = data['metadata']?['playlistMetadataRenderer'] as Map?;
  final title = (metadata?['title'] as String?)?.trim();
  if (title == null || title.isEmpty) return null;
  final initialRows = _maps(data['contents'])
      .map((item) => (item['itemSectionRenderer'] as Map?)?['contents'])
      .whereType<List>()
      .firstWhere(
          (items) => items.any((item) =>
              item is Map &&
              (item['lockupViewModel']?['contentType'] ==
                      'LOCKUP_CONTENT_TYPE_VIDEO' ||
                  item.containsKey('playlistVideoRenderer'))),
          orElse: () => []);
  if (initialRows.isEmpty) return null;

  final version = RegExp(r'"INNERTUBE_CLIENT_VERSION":"([^"]+)"')
      .firstMatch(html)
      ?.group(1);
  final tracks = <Map<String, dynamic>>[];
  final seenTokens = <String>{};
  var rows = initialRows;
  while (true) {
    String? token;
    for (final row in rows.whereType<Map>()) {
      final current = row['continuationItemViewModel']?['continuationCommand']
              ?['innertubeCommand']?['continuationCommand']?['token'] ??
          row['continuationItemRenderer']?['continuationEndpoint']
              ?['continuationCommand']?['token'];
      if (current is String && current.isNotEmpty) token = current;
      final model = row['lockupViewModel'] as Map?;
      final legacy = row['playlistVideoRenderer'] as Map?;
      if (model != null && model['contentType'] != 'LOCKUP_CONTENT_TYPE_VIDEO') {
        continue;
      }
      final videoId = (model?['contentId'] ?? legacy?['videoId']) as String?;
      if (videoId == null || !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId)) {
        continue;
      }

      final info = model?['metadata']?['lockupMetadataViewModel'];
      final rawTitle = (info?['title']?['content'] ??
          legacy?['title']?['runs']?[0]?['text']) as String?;
      if (rawTitle == null || rawTitle.trim().isEmpty) continue;
      final author = (info?['metadata']?['contentMetadataViewModel']
                  ?['metadataRows']?[0]?['metadataParts']?[0]?['text']
              ?['content'] ??
          legacy?['shortBylineText']?['runs']?[0]?['text']) as String?;
      final clean = extractCleanTrack(rawTitle, author);
      final options = model?['contentImage']?['thumbnailViewModel'];
      final durationText = _maps(options?['overlays'])
          .map((item) => item['thumbnailBadgeViewModel']?['text'])
          .whereType<String>()
          .firstOrNull;
      final duration = (legacy?['lengthSeconds'] is String
              ? int.tryParse(legacy!['lengthSeconds'] as String)
              : null) ??
          parseDurationSeconds(durationText ?? '');
      tracks.add({
        'id': 'yt:$videoId',
        'source': 'ytmusic',
        'title': clean.track,
        'artists': [
          if ((clean.artist ?? author ?? '').isNotEmpty) clean.artist ?? author!
        ],
        'artwork': 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        'duration_ms': duration == null ? null : duration * 1000,
        'extra': {'video_id': videoId},
      });
      if (tracks.length > 5000) {
        throw StateError('A playlist excede 5.000 faixas');
      }
    }
    if (token == null) break;
    if (version == null || !seenTokens.add(token)) {
      throw StateError('Não foi possível continuar a leitura da playlist');
    }
    final page = await engineDio.post<Map<String, dynamic>>(
      'https://www.youtube.com/youtubei/v1/browse?prettyPrint=false',
      data: {
        'context': {
          'client': {
            'clientName': 'WEB',
            'clientVersion': version,
            'hl': 'pt',
            'gl': 'BR'
          }
        },
        'continuation': token,
      },
      options: Options(headers: {
        'origin': 'https://www.youtube.com',
        'referer': url,
        'x-youtube-client-name': '1',
        'x-youtube-client-version': version,
      }),
    );
    final actions = (page.data?['onResponseReceivedActions'] ??
        page.data?['onResponseReceivedCommands']) as List?;
    final next = actions
        ?.whereType<Map>()
        .map((action) =>
            action['appendContinuationItemsAction']?['continuationItems'])
        .whereType<List>()
        .expand((items) => items)
        .toList();
    if (next == null || next.isEmpty) {
      throw StateError('Página da playlist indisponível');
    }
    rows = next;
  }
  return {
    'playlist': {
      'id': 'ytpl:$id',
      'source': 'ytmusic',
      'title': title,
      'description': metadata?['description'],
      'artwork': tracks.firstOrNull?['artwork'],
      'track_count': tracks.length,
    },
    'tracks': tracks,
  };
}

Iterable<Map> _maps(Object? node) sync* {
  if (node is Map) {
    yield node;
    for (final value in node.values) {
      yield* _maps(value);
    }
  } else if (node is List) {
    for (final value in node) {
      yield* _maps(value);
    }
  }
}
