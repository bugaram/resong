import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import 'engine_utils.dart';

class GeniusLyricsClient {
  GeniusLyricsClient({Dio? dio}) : _dio = dio ?? engineDio;

  static const _host = 'genius.com';
  static const _timeout = Duration(seconds: 7);
  static final _songPath =
      RegExp(r'^/[a-z0-9][a-z0-9-]*-lyrics$', caseSensitive: false);
  static final _spaces = RegExp(r'[\s\u00a0\u2000-\u200b\u202f]+');
  static final _placeholder = RegExp(
    r"^\[?(?:lyrics (?:are )?(?:not available|unavailable|coming soon)|"
    r"sign (?:in|up) to (?:read|view|see) (?:the )?lyrics|"
    r"subscribe to (?:read|view|see) (?:the )?(?:full )?lyrics)[.!]?\]?$",
    caseSensitive: false,
  );

  final Dio _dio;

  /// Browser-only alternative. The caller may offer this link for an explicit
  /// user action; it is a search, without any verified Genius song match.
  static Uri? externalSearchUri({required String track, String? artist}) {
    final query = _query(track, artist);
    return query == null ? null : Uri.https(_host, '/search', {'q': query});
  }

  Future<String?> getPlainLyrics(
      {required String track, String? artist}) async {
    if (artist == null) return null;
    final query = _query(track, artist);
    if (query == null) return null;

    final cancel = CancelToken();
    try {
      return await _lookup(track, artist, query, cancel).timeout(_timeout,
          onTimeout: () {
        cancel.cancel();
        return null;
      });
    } on Exception {
      return null;
    }
  }

  Future<String?> _lookup(
      String track, String artist, String query, CancelToken cancel) async {
    // The anonymous website search returns song metadata. Do not use the
    // OAuth API, guess a lyric slug, or try to pass an access challenge.
    final search = Uri.https(_host, '/api/search/song', {'q': query});
    final json = await _getPublicBody(search, 'application/json', cancel);
    if (json == null) return null;
    final song = _uniqueSong(jsonDecode(json), track, artist);
    if (song == null) return null;

    final page = await _getPublicBody(song, 'text/html', cancel);
    if (page == null) return null;
    return _publishedLyrics(page, song);
  }

  Future<String?> _getPublicBody(
      Uri uri, String contentType, CancelToken cancel) async {
    final response = await _dio.getUri<ResponseBody>(
      uri,
      cancelToken: cancel,
      options: Options(
        headers: {
          'accept': contentType,
          'user-agent': 'resong ( https://github.com/fraudar/resong )',
        },
        responseType: ResponseType.stream,
        followRedirects: false,
        receiveTimeout: _timeout,
      ),
    );
    final body = response.data;
    if (body == null) return null;
    final mime =
        response.headers.value('content-type')?.split(';').first.trim();
    if (response.statusCode != 200 ||
        response.realUri != uri ||
        mime != contentType) {
      cancel.cancel();
      return null;
    }

    const maxBytes = 4 * 1024 * 1024;
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in body.stream) {
      if (bytes.length + chunk.length > maxBytes) {
        cancel.cancel();
        return null;
      }
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes());
  }

  static String? _query(String track, String? artist) {
    if (artist == null) return null;
    final trimmedTrack = track.replaceAll(_spaces, ' ').trim();
    final trimmedArtist = artist.replaceAll(_spaces, ' ').trim();
    if (trimmedTrack.isEmpty || trimmedArtist.isEmpty) return null;
    final query = '$trimmedTrack $trimmedArtist';
    return query.length <= 300 ? query : null;
  }

  // Only normalize presentation differences. In particular, don't strip
  // editions, bracketed subtitles, punctuation, or diacritics.
  static String _matchKey(String value) => value
      .replaceAll(_spaces, ' ')
      .replaceAll('’', "'")
      .replaceAll(RegExp('[–—]'), '-')
      .trim()
      .toLowerCase();

  static Uri? _uniqueSong(Object? json, String track, String artist) {
    if (json is! Map || json['meta'] is! Map || json['meta']['status'] != 200) {
      return null;
    }
    final response = json['response'];
    final sections = response is Map ? response['sections'] : null;
    if (sections is! List) return null;
    final artistKey = _matchKey(artist);
    final trackKey = _matchKey(track);

    final matches = <Uri, bool>{};
    for (final section in sections.whereType<Map>()) {
      if (section['type'] != 'song' || section['hits'] is! List) continue;
      for (final hit in (section['hits'] as List).whereType<Map>()) {
        final result = hit['result'];
        if (hit['type'] != 'song' || result is! Map) continue;
        final title = result['title'];
        final primaryArtist = result['primary_artist_names'];
        if (title is! String ||
            _matchKey(title) != trackKey ||
            primaryArtist is! String ||
            _matchKey(primaryArtist) != artistKey) {
          continue;
        }
        final rawUrl = result['url'];
        final url = rawUrl is String ? Uri.tryParse(rawUrl) : null;
        if (url == null || !_isSongUri(url)) continue;
        final published = result['hidden'] == false &&
            result['instrumental'] == false &&
            result['lyrics_state'] == 'complete';
        // Unpublished matches still count toward ambiguity.
        matches[url] = (matches[url] ?? true) && published;
      }
    }
    if (matches.length != 1) return null;
    final match = matches.entries.single;
    return match.value ? match.key : null;
  }

  static bool _isSongUri(Uri url) =>
      url.scheme == 'https' &&
      url.host == _host &&
      !url.hasPort &&
      url.userInfo.isEmpty &&
      !url.hasQuery &&
      !url.hasFragment &&
      _songPath.hasMatch(url.path);

  static String? _publishedLyrics(String page, Uri song) {
    final document = html.parse(page);
    if (document.head
            ?.querySelector('link[rel="canonical"]')
            ?.attributes['href'] !=
        '$song') {
      return null;
    }
    // Do not read lyrics out of scripts, data blobs, page descriptions or
    // hidden markup. Only the website's public lyrics containers count.
    final text = StringBuffer();
    for (final root
        in document.querySelectorAll('div[data-lyrics-container="true"]')) {
      if (_hasExcludedAncestor(root)) continue;
      _writeText(root, text);
      text.writeln();
    }
    final lines = text
        .toString()
        .replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\u200b\ufeff]'), '')
        .split('\n')
        .map((line) => line.replaceAll(_spaces, ' ').trim());
    final plain = lines.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    if (plain.isEmpty ||
        !RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(plain) ||
        lines.any(_placeholder.hasMatch)) {
      return null;
    }
    return plain;
  }

  static const _excludedTags = {
    'aside',
    'button',
    'form',
    'iframe',
    'input',
    'noscript',
    'script',
    'style',
    'svg',
    'template',
  };
  static final _hiddenStyle = RegExp(
    r'(?:^|;)\s*(?:display\s*:\s*none|visibility\s*:\s*hidden|'
    r'content-visibility\s*:\s*hidden)\s*(?:!important\s*)?(?:;|$)',
    caseSensitive: false,
  );

  static bool _isExcluded(Element element) =>
      _excludedTags.contains(element.localName) ||
      element.attributes.containsKey('hidden') ||
      element.attributes.containsKey('inert') ||
      element.attributes['aria-hidden'] == 'true' ||
      element.attributes['data-exclude-from-selection'] == 'true' ||
      _hiddenStyle.hasMatch(element.attributes['style'] ?? '');

  static bool _hasExcludedAncestor(Element root) {
    for (Element? parent = root.parent;
        parent != null;
        parent = parent.parent) {
      if (_isExcluded(parent) ||
          parent.attributes['data-lyrics-container'] == 'true') {
        return true;
      }
    }
    return false;
  }

  static void _writeText(Node node, StringBuffer text) {
    if (node is Text) {
      // Newlines in source HTML are ordinary whitespace. Only explicit
      // breaks or paragraphs within the lyric container start new lines.
      text.write(node.data.replaceAll(RegExp(r'[\r\n\t]+'), ' '));
      return;
    }
    if (node is! Element || _isExcluded(node)) return;
    if (node.localName == 'br' || node.localName == 'p') text.writeln();
    for (final child in node.nodes) {
      _writeText(child, text);
    }
    if (node.localName == 'p') text.writeln();
  }
}
