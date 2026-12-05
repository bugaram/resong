import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';

import '../core/discography.dart';
import 'engine_utils.dart';

class MusicBrainzClient {
  MusicBrainzClient._();
  static final instance = MusicBrainzClient._();

  Future<void> _requests = Future.value();
  final _clock = Stopwatch()..start();
  int _nextRequestMs = 0;
  int _queued = 0;
  final _jitter = Random();
  static const pageSize = 50;

  Future<Map<String, dynamic>> _get(
      String path, Map<String, dynamic> query) async {
    final key = 'musicbrainz:$path:$query';
    final cached = engineCache.get<Map<String, dynamic>>(key);
    if (cached != null) return cached;
    if (_queued >= 8) {
      throw StateError('Há outras consultas ao MusicBrainz em andamento.');
    }
    _queued++;

    final work = _requests.then((_) async {
      final hit = engineCache.get<Map<String, dynamic>>(key);
      if (hit != null) return hit;
      for (var attempt = 0; attempt < 2; attempt++) {
        final wait = _nextRequestMs - _clock.elapsedMilliseconds;
        if (wait > 5000) break;
        if (wait > 0) await Future<void>.delayed(Duration(milliseconds: wait));
        _nextRequestMs = _clock.elapsedMilliseconds + 1100;
        final Response<String> res;
        try {
          res = await engineDio.get<String>(
            'https://musicbrainz.org/ws/2/$path',
            queryParameters: {...query, 'fmt': 'json'},
            options: Options(
              responseType: ResponseType.plain,
              validateStatus: (code) => code != null,
              headers: {
                'user-agent': 'resong ( https://github.com/fraudar/resong )',
                'accept': 'application/json',
              },
              receiveTimeout: const Duration(seconds: 8),
            ),
          );
        } on DioException catch (e) {
          if (attempt != 0 ||
              !{
                DioExceptionType.connectionError,
                DioExceptionType.connectionTimeout,
                DioExceptionType.receiveTimeout,
              }.contains(e.type)) {
            rethrow;
          }
          _defer(1800);
          continue;
        }
        if (res.statusCode == 200 && res.data != null) {
          final data = jsonDecode(res.data!) as Map<String, dynamic>;
          engineCache.set(key, data, const Duration(hours: 6));
          return data;
        }
        if (!const {408, 429, 500, 502, 503, 504}.contains(res.statusCode)) {
          break;
        }
        _defer(_retryDelay(res.headers.value('retry-after')) ?? 2200);
      }
      throw StateError('O MusicBrainz está temporariamente indisponível.');
    });
    _requests = work.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    try {
      return await work;
    } finally {
      _queued--;
    }
  }

  void _defer(int millis) {
    _nextRequestMs = max(_nextRequestMs,
        _clock.elapsedMilliseconds + millis + _jitter.nextInt(300));
  }

  static int? _retryDelay(String? value) {
    if (value == null) return null;
    final seconds = int.tryParse(value);
    if (seconds != null && seconds >= 0) return seconds * 1000;
    try {
      return max(
          0, HttpDate.parse(value).difference(DateTime.now()).inMilliseconds);
    } on FormatException {
      return null;
    }
  }

  static String artistQuery(String name) =>
      'artist:"${name.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

  Future<Map<String, dynamic>> findArtists(String name) async {
    final clean = name.trim();
    if (clean.isEmpty || clean.length > 180) {
      throw const FormatException('Nome de artista inválido.');
    }
    return _get('artist', {'query': artistQuery(clean), 'limit': 12});
  }

  Future<Map<String, dynamic>> releases(String artistId, int offset) async {
    if (!isMusicBrainzId(artistId) || offset < 0) {
      throw const FormatException('Página de discografia inválida.');
    }
    final result = await _get('release-group',
        {'artist': artistId, 'limit': pageSize, 'offset': offset});
    final received = (result['release-groups'] as List?)?.length ?? 0;
    final count = result['release-group-count'] as int? ?? 0;
    final next = offset + received;
    return {
      ...result,
      'next_offset': received > 0 && next < count ? next : null
    };
  }
}
