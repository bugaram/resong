// language: Dart, file: lib/engine/stream_resolver.dart, target: mobile + desktop, runtime: resong engine
import 'addon_client.dart';
import 'audius_client.dart';
import 'bandcamp_client.dart';
import 'deezer_client.dart';
import 'engine_utils.dart';
import 'local_store.dart';
import 'soundcloud_client.dart';
import 'spotify_client.dart';
import 'ytmusic_client.dart';

class ResolveException implements Exception {
  ResolveException(this.message, {this.status = 502, String? code})
      : code = code ??
            (status == 400
                ? 'invalid'
                : (status == 401 || status == 403 || status == 429)
                    ? 'gated'
                    : 'unavailable');

  final String message;
  final int status;
  final String code;

  @override
  String toString() => message;
}

class StreamResolver {
  StreamResolver._();
  static final StreamResolver instance = StreamResolver._();

  ({String source, String rest}) _parseId(String id) {
    if (id.startsWith('addon:')) return (source: 'addon', rest: id);
    if (id.startsWith('yt:')) return (source: 'yt', rest: id.substring(3));
    if (id.startsWith('sc:')) return (source: 'sc', rest: id.substring(3));
    if (id.startsWith('sp:')) return (source: 'sp', rest: id.substring(3));
    if (id.startsWith('au:')) return (source: 'au', rest: id.substring(3));
    if (id.startsWith('bc:')) return (source: 'bc', rest: id);
    if (RegExp(r'^dz:track:[1-9][0-9]{0,17}$').hasMatch(id)) {
      return (source: 'dz', rest: id.substring(9));
    }
    throw ResolveException('ID de faixa desconhecido: $id', status: 400);
  }

  /// Compara a duração esperada (metadados) com a do candidato. Rejeita
  /// preview/trecho: tolerância generosa de 25% ou 20s, o que for maior.
  /// Sem duração esperada, aceita — o filtro só protege quando há referência.
  static bool _durationMatches(int? expectedMs, Object? candidateMs) {
    if (expectedMs == null || expectedMs <= 0) return true;
    final cand = (candidateMs as num?)?.toInt();
    if (cand == null || cand <= 0) return true;
    final diff = (cand - expectedMs).abs();
    final tolerance = expectedMs * 0.25 > 20000 ? expectedMs * 0.25 : 20000;
    return diff <= tolerance;
  }

  static bool _catalogCandidateMatches(
    Map<String, dynamic> candidate,
    String title,
    List<String> artists,
  ) {
    final candidateTitle = candidate['title'];
    if (candidateTitle is! String || tokenSimilarity(title, candidateTitle) < 0.8) return false;
    final names = candidate['artists'];
    if (artists.isEmpty) return false;
    return names is List && names.whereType<String>().any(
      (name) => artists.any((expected) => tokenSimilarity(expected, name) >= 0.8),
    );
  }

  Future<ResolvedStreamResult?> _fallbackSoundCloud(
    String? title,
    List<String> artists, {
    bool progressiveOnly = false,
    int? durationMs,
  }) async {
    if (title == null || title.trim().isEmpty) return null;
    final query = [title, if (artists.isNotEmpty) artists.first].join(' ').trim();
    if (query.isEmpty) return null;
    final hits = await SoundCloudClient.instance.search(query, limit: 8);
    for (final cand in hits) {
      final id = cand['id'] as String? ?? '';
      if (!id.startsWith('sc:')) continue;
      if (!_durationMatches(durationMs, cand['duration_ms'])) continue;
      final sc = await SoundCloudClient.instance.resolveStream(id.substring(3), progressiveOnly: progressiveOnly);
      if (sc != null) return sc;
    }
    return null;
  }

  Future<ResolvedStreamResult> resolveStream(
    String id, {
    String? title,
    List<String> artists = const [],
    int? durationMs,
    String? isrc,
    String? album,
    bool progressive = false,
    bool forDownload = false,
  }) async {
    final parsed = _parseId(id);
    final needDownload = forDownload || progressive;
    if (parsed.source == 'dz' && forDownload) {
      throw ResolveException(
        'Faixas do catálogo Deezer não são baixadas pelo resong',
        status: 403,
        code: 'download_disabled',
      );
    }

    if (parsed.source == 'bc') {
      if (needDownload) {
        throw ResolveException(
          'Downloads do Bandcamp não são suportados',
          status: 403,
          code: 'download_disabled',
        );
      }
      final stream = await BandcampClient.instance.resolveStream(parsed.rest);
      if (stream != null) return stream;
      throw ResolveException('Áudio público do Bandcamp indisponível');
    }

    if (parsed.source == 'addon') {
      final addon = AddonClient.instance.parseAddonTrackId(id);
      if (addon == null) throw ResolveException('ID de addon inválido: $id', status: 400);
      final src = LocalStore.instance.getAddonSource(addon.configId);
      final directAllowed = !needDownload || (src?['allow_downloads'] != false);
      if (directAllowed) {
        final direct = await AddonClient.instance.resolveStream(addon.configId, addon.remoteId, durationMs: durationMs);
        if (direct != null && (!progressive || direct.kind == 'direct')) return direct;
      }

      final crossAddon = await AddonClient.instance.fallbackStream(
        title: title,
        artists: artists,
        durationMs: durationMs,
        excludeSourceId: addon.configId,
        requireDownloadsAllowed: needDownload,
      );
      if (crossAddon != null && (!progressive || crossAddon.kind == 'direct')) return crossAddon;

      if (title != null && title.isNotEmpty) {
        final matched = await YtMusicClient.instance.matchTrack(title, artists, durationMs: durationMs);
        final matchedId = matched?['id'] as String?;
        if (matchedId != null && matchedId.startsWith('yt:')) {
          return YtMusicClient.instance.resolveStream(
            matchedId.substring(3),
            title: title,
            artists: artists,
            progressive: progressive,
          );
        }
        final sc = await _fallbackSoundCloud(title, artists, progressiveOnly: progressive, durationMs: durationMs);
        if (sc != null) return sc;
      }
      throw ResolveException('Stream do addon indisponível');
    }

    if (parsed.source == 'au') {
      final au = await AudiusClient.instance.resolveStream(parsed.rest);
      if (au != null) return au;
      throw ResolveException('Stream do Audius indisponível');
    }

    if (parsed.source == 'sc') {
      final sc = await SoundCloudClient.instance.resolveStream(parsed.rest, progressiveOnly: progressive);
      if (sc != null) return sc;
      if (progressive && title != null && title.isNotEmpty) {
        final matched = await YtMusicClient.instance.matchTrack(title, artists, durationMs: durationMs);
        final mId = matched?['id'] as String?;
        if (mId != null && mId.startsWith('yt:')) {
          return YtMusicClient.instance.resolveStream(
            mId.substring(3),
            title: title,
            artists: artists,
            progressive: progressive,
          );
        }
      }
      throw ResolveException('Stream do SoundCloud indisponível');
    }

    if (parsed.source == 'yt') {
      return YtMusicClient.instance.resolveStream(
        parsed.rest,
        title: title,
        artists: artists,
        progressive: progressive,
      );
    }

    // Spotify/Deezer: metadados do catálogo, áudio de outra fonte.
    var effectiveTitle = title;
    var effectiveArtists = artists;
    var effectiveDur = durationMs;
    var effectiveIsrc = isrc;
    var effectiveAlbum = album;

    final attempted = <String>{};
    Future<ResolvedStreamResult?> tryMatch(String matchId) async {
      if (!attempted.add(matchId)) return null;
      try {
        if (matchId.startsWith('yt:')) {
          return await YtMusicClient.instance.resolveStream(
            matchId.substring(3),
            title: effectiveTitle,
            artists: effectiveArtists,
            progressive: progressive,
          );
        }
        if (matchId.startsWith('sc:')) {
          return await SoundCloudClient.instance.resolveStream(
            matchId.substring(3), progressiveOnly: progressive,
          );
        }
        if (matchId.startsWith('au:')) {
          return await AudiusClient.instance.resolveStream(matchId.substring(3));
        }
      } catch (_) {
        // An unavailable match must not block the next provider.
      }
      return null;
    }

    final cachedMatch = LocalStore.instance.getMatch(id);
    if (cachedMatch != null) {
      final stream = await tryMatch(cachedMatch);
      if (stream != null) return stream;
      await LocalStore.instance.clearMatch(id);
    }

    if (effectiveTitle == null || effectiveTitle.isEmpty || effectiveArtists.isEmpty ||
        (parsed.source == 'sp' && effectiveIsrc == null)) {
      final fetched = switch (parsed.source) {
        'sp' when id.startsWith('sp:track:') => await SpotifyClient.instance.track(parsed.rest.substring(6)),
        'dz' => await DeezerClient.instance.track(parsed.rest),
        _ => null,
      };
      if (fetched != null) {
        effectiveTitle = (effectiveTitle != null && effectiveTitle.isNotEmpty) ? effectiveTitle : fetched['title'] as String?;
        effectiveArtists = effectiveArtists.isNotEmpty ? effectiveArtists : ((fetched['artists'] as List?)?.cast<String>() ?? const []);
        effectiveDur ??= (fetched['duration_ms'] as num?)?.toInt();
        effectiveIsrc ??= (fetched['extra'] as Map?)?['isrc'] as String?;
        effectiveAlbum ??= fetched['album'] as String?;
      }
    }

    if (effectiveTitle == null || effectiveTitle.trim().isEmpty || effectiveArtists.isEmpty) {
      throw ResolveException('Faixa de catálogo requer título e artista para encontrar áudio equivalente', status: 400);
    }

    final matched = await YtMusicClient.instance.matchTrack(
      effectiveTitle,
      effectiveArtists,
      durationMs: effectiveDur,
      isrc: effectiveIsrc,
      albumName: effectiveAlbum,
    ).catchError((_) => null);
    final mId = matched?['id'] as String?;
    if (mId != null) {
      final stream = await tryMatch(mId);
      if (stream != null) {
        await LocalStore.instance.saveMatch(id, mId);
        return stream;
      }
    }

    final scHits = await SoundCloudClient.instance.search(
      [effectiveTitle, if (effectiveArtists.isNotEmpty) effectiveArtists.first].join(' '),
      limit: 8,
    ).catchError((_) => <Map<String, dynamic>>[]);
    for (final cand in scHits) {
      final cid = cand['id'] as String? ?? '';
      if (!cid.startsWith('sc:')) continue;
      if (!_durationMatches(effectiveDur, cand['duration_ms'])) continue;
      if (!_catalogCandidateMatches(cand, effectiveTitle, effectiveArtists)) continue;
      final sc = await tryMatch(cid);
      if (sc != null) {
        await LocalStore.instance.saveMatch(id, cid);
        return sc;
      }
    }

    final auHits = await AudiusClient.instance.search(
      [effectiveTitle, if (effectiveArtists.isNotEmpty) effectiveArtists.first].join(' '),
      limit: 5,
    ).catchError((_) => <Map<String, dynamic>>[]);
    for (final cand in auHits) {
      final cid = cand['id'] as String? ?? '';
      if (!cid.startsWith('au:')) continue;
      if (!_durationMatches(effectiveDur, cand['duration_ms'])) continue;
      if (!_catalogCandidateMatches(cand, effectiveTitle, effectiveArtists)) continue;
      final au = await tryMatch(cid);
      if (au != null) {
        await LocalStore.instance.saveMatch(id, cid);
        return au;
      }
    }

    throw ResolveException('Não foi possível resolver áudio para esta faixa', status: 504);
  }
}
