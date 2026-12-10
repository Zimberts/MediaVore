import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:mediavore/core/error/exceptions.dart';
import 'package:mediavore/core/utils/json_maps.dart';

/// Name of the [Dio] dedicated to video link resolution: the app-wide one is
/// tuned for TMDB (rate limit, retries) and app tests answer it with a fake
/// TMDB server.
const String videoLinkDioName = 'video-link';

/// Builds the [Dio] used to resolve video links (oEmbed, Dailymotion API,
/// Open Graph): bounded timeouts, no rate limiting and no retry (the resolved
/// HTML pages and oEmbed payloads are small).
Dio createVideoLinkDio() => Dio(
  BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 10),
    sendTimeout: const Duration(seconds: 10),
  ),
);

/// Video platform detected from a link.
enum VideoLinkProvider { youtube, vimeo, dailymotion, web }

/// Structured metadata extracted from a video link. Field values are `null`
/// when the source could not provide them (e.g. YouTube oEmbed never returns a
/// duration or a release date).
class VideoLinkDraft {
  const VideoLinkDraft({
    required this.sourceUrl,
    required this.sourceProvider,
    this.title,
    this.author,
    this.thumbnailUrl,
    this.description,
    this.durationMinutes,
    this.releaseDate,
  });

  final String? title;
  final String? author;
  final String? thumbnailUrl;
  final String? description;

  /// Total length in minutes, rounded up from seconds.
  final int? durationMinutes;

  /// Release date as `yyyy-MM-dd` when the source provides one.
  final String? releaseDate;

  /// Normalized link the draft was resolved from.
  final String sourceUrl;
  final VideoLinkProvider sourceProvider;
}

/// Resolves the metadata of a media link (YouTube, Vimeo, Dailymotion, or any
/// web page through Open Graph) so the manual media form can prefill its
/// fields.
///
/// Throws a [VideoLinkException] with [VideoLinkFailure.invalidUrl] for links
/// that are not URLs, [VideoLinkFailure.notFound] when the video does not
/// exist (HTTP 404), [VideoLinkFailure.network] on transport failures, and
/// [VideoLinkFailure.noMetadata] when nothing usable could be extracted.
@lazySingleton
class VideoLinkResolver {
  /// The dedicated, timeout-bounded [Dio] of [videoLinkDioName].
  final Dio dio;

  VideoLinkResolver(@Named(videoLinkDioName) this.dio);

  /// Normalizes a pasted link into the canonical form used for storage and
  /// duplicate detection: a `youtu.be`, `youtube.com/watch`, `shorts`,
  /// `embed` or `live` link becomes `https://www.youtube.com/watch?v=<id>`, a
  /// Vimeo link becomes `https://vimeo.com/<id>` and a Dailymotion link
  /// becomes `https://www.dailymotion.com/video/<id>`. A `https://` scheme is
  /// added when missing (typed or copied links such as
  /// `youtube.com/watch?v=…` or `vimeo.com/123`). Unrecognized links are
  /// returned trimmed, with their scheme completed when one was missing.
  static String normalizeVideoUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return trimmed;
    final candidate = _withHttpsScheme(trimmed);
    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.host.isEmpty) return trimmed;
    return switch (detectVideoProvider(candidate)) {
      VideoLinkProvider.youtube => _normalizeYouTube(uri),
      VideoLinkProvider.vimeo => _normalizeVimeo(uri),
      VideoLinkProvider.dailymotion => _normalizeDailymotion(uri),
      VideoLinkProvider.web => candidate,
    };
  }

  /// Completes [input] with `https://` when it has no scheme. Inputs carrying
  /// whitespace are left unchanged: `Uri` would otherwise parse a made-up
  /// host out of `https://not a url`, turning garbage into a "valid" link
  /// that [resolve] would only reject after a network call.
  static String _withHttpsScheme(String input) {
    final parsed = Uri.tryParse(input);
    if (parsed != null && parsed.hasScheme) return input;
    if (input.contains(RegExp(r'\s'))) return input;
    return 'https://$input';
  }

  /// Detects the video platform of [url] from its host name.
  static VideoLinkProvider detectVideoProvider(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (host == 'youtu.be' ||
        host.endsWith('.youtu.be') ||
        host == 'youtube.com' ||
        host.endsWith('.youtube.com')) {
      return VideoLinkProvider.youtube;
    }
    if (host == 'vimeo.com' || host.endsWith('.vimeo.com')) {
      return VideoLinkProvider.vimeo;
    }
    if (host == 'dai.ly' ||
        host.endsWith('.dai.ly') ||
        host == 'dailymotion.com' ||
        host.endsWith('.dailymotion.com')) {
      return VideoLinkProvider.dailymotion;
    }
    return VideoLinkProvider.web;
  }

  /// Extracts the metadata of the Open Graph and Twitter-card `<meta>` tags of
  /// [html], as a map of `property`/`name`/`itemprop` to decoded `content`.
  ///
  /// Attribute order (`property` vs `content` first) does not matter, tags may
  /// use single or double quotes, and HTML entities (named like `&amp;` and
  /// numeric like `&#39;` / `&#x27;`) are decoded. Keys are lowercased; the
  /// first occurrence wins.
  @visibleForTesting
  static Map<String, String> parseOpenGraph(String html) {
    final metas = <String, String>{};
    final metaTag = RegExp(r'<meta\b[^>]*>', caseSensitive: false);
    final keyAttr = RegExp(
      r'''(?:property|name|itemprop)\s*=\s*("([^"]*)"|'([^']*)'|([^\s"'>]+))''',
      caseSensitive: false,
    );
    final contentAttr = RegExp(
      r'''content\s*=\s*("([^"]*)"|'([^']*)'|([^\s"'>]+))''',
      caseSensitive: false,
    );
    for (final match in metaTag.allMatches(html)) {
      final tag = match.group(0)!;
      final keyMatch = keyAttr.firstMatch(tag);
      final contentMatch = contentAttr.firstMatch(tag);
      if (keyMatch == null || contentMatch == null) continue;
      final key = _attrGroup(keyMatch)?.toLowerCase() ?? '';
      final raw = _attrGroup(contentMatch) ?? '';
      if (key.isEmpty || raw.isEmpty) continue;
      metas.putIfAbsent(key, () => _decodeEntities(raw));
    }
    return metas;
  }

  /// Parses an ISO-8601 duration string (e.g. `PT1H30M`, `PT45S`, `P1DT2H`)
  /// into a total number of seconds, or `null` when [duration] is not in that
  /// form.
  @visibleForTesting
  static int? parseIsoDurationToSeconds(String? duration) {
    if (duration == null || duration.isEmpty) return null;
    final rest = duration.trim().toUpperCase();
    if (!rest.startsWith('P')) return null;
    var cursor = rest.substring(1);
    var seconds = 0;
    var found = false;

    final days = RegExp(r'^(\d+)D').firstMatch(cursor);
    if (days != null) {
      seconds += int.parse(days.group(1)!) * 24 * 60 * 60;
      cursor = cursor.substring(days.group(0)!.length);
      found = true;
    }
    if (cursor.isEmpty) return found ? seconds : null;
    if (!cursor.startsWith('T')) return null;
    cursor = cursor.substring(1);

    final hours = RegExp(r'^(\d+)H').firstMatch(cursor);
    if (hours != null) {
      seconds += int.parse(hours.group(1)!) * 60 * 60;
      cursor = cursor.substring(hours.group(0)!.length);
      found = true;
    }
    final minutes = RegExp(r'^(\d+)M').firstMatch(cursor);
    if (minutes != null) {
      seconds += int.parse(minutes.group(1)!) * 60;
      cursor = cursor.substring(minutes.group(0)!.length);
      found = true;
    }
    final secs = RegExp(r'^(\d+(?:\.\d+)?)S').firstMatch(cursor);
    if (secs != null) {
      seconds += (double.parse(secs.group(1)!) * 1000).round() ~/ 1000;
      cursor = cursor.substring(secs.group(0)!.length);
      found = true;
    }
    return cursor.isEmpty && found ? seconds : null;
  }

  /// Resolves [link] into a [VideoLinkDraft].
  ///
  /// The link is normalized first; the normalized URL is stored in the draft
  /// and is the key used for duplicate detection.
  Future<VideoLinkDraft> resolve(String link) async {
    final sourceUrl = normalizeVideoUrl(link);
    final uri = Uri.tryParse(sourceUrl);
    final validScheme =
        uri != null && (uri.isScheme('http') || uri.isScheme('https'));
    if (sourceUrl.isEmpty || uri == null || uri.host.isEmpty || !validScheme) {
      throw const VideoLinkException(
        VideoLinkFailure.invalidUrl,
        'Invalid video link',
      );
    }
    return switch (detectVideoProvider(sourceUrl)) {
      VideoLinkProvider.youtube => _resolveFromOEmbed(
        sourceUrl: sourceUrl,
        provider: VideoLinkProvider.youtube,
        endpoint: 'https://www.youtube.com/oembed',
        query: {'url': sourceUrl, 'format': 'json'},
      ),
      VideoLinkProvider.vimeo => _resolveFromOEmbed(
        sourceUrl: sourceUrl,
        provider: VideoLinkProvider.vimeo,
        endpoint: 'https://vimeo.com/api/oembed.json',
        query: {'url': sourceUrl},
      ),
      VideoLinkProvider.dailymotion => _resolveDailymotion(sourceUrl),
      VideoLinkProvider.web => _resolveFromWeb(sourceUrl),
    };
  }

  Future<VideoLinkDraft> _resolveFromOEmbed({
    required String sourceUrl,
    required VideoLinkProvider provider,
    required String endpoint,
    required Map<String, dynamic> query,
  }) async {
    final data = await _fetchJson(endpoint, query);
    final json = jsonObject(data);
    final title = _string(json?['title']);
    if (json == null || title == null) {
      throw const VideoLinkException(
        VideoLinkFailure.noMetadata,
        'No metadata in oEmbed response',
      );
    }
    return VideoLinkDraft(
      title: title,
      author: _string(json['author_name']),
      thumbnailUrl:
          _string(json['thumbnail_url']) ?? _string(json['thumbnailUrl']),
      description: _string(json['description']),
      durationMinutes: _secondsToMinutes(json['duration']),
      // Vimeo writes `2013-10-15 14:08:29`: keep the date part only.
      releaseDate: _datePart(_string(json['upload_date'])),
      sourceUrl: sourceUrl,
      sourceProvider: provider,
    );
  }

  Future<VideoLinkDraft> _resolveDailymotion(String sourceUrl) async {
    final id = _dailymotionId(sourceUrl);
    if (id == null) {
      throw const VideoLinkException(
        VideoLinkFailure.invalidUrl,
        'Invalid Dailymotion link',
      );
    }
    final data = await _fetchJson('https://api.dailymotion.com/video/$id', {
      'fields':
          'title,description,thumbnail_720_url,owner.screenname,duration,'
          'created_time',
    });
    final json = jsonObject(data);
    final title = _string(json?['title']);
    if (json == null || title == null) {
      throw const VideoLinkException(
        VideoLinkFailure.noMetadata,
        'No metadata in Dailymotion response',
      );
    }
    // The API returns requested sub-fields flat ("owner.screenname"); keep the
    // nested shape as a fallback.
    final owner = jsonObject(json['owner']);
    return VideoLinkDraft(
      title: title,
      author:
          _string(json['owner.screenname']) ?? _string(owner?['screenname']),
      thumbnailUrl: _string(json['thumbnail_720_url']),
      description: _string(json['description']),
      durationMinutes: _secondsToMinutes(json['duration']),
      releaseDate: _unixSecondsToDate(json['created_time']),
      sourceUrl: sourceUrl,
      sourceProvider: VideoLinkProvider.dailymotion,
    );
  }

  /// Desktop-like `User-Agent` so sites serve their full Open Graph tags
  /// instead of a mobile or bot-blocked page (a bare `Dart/x (dart:io)`
  /// header turns many pages into 403s or tag-less shells).
  static const String _desktopUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/124.0.0.0 Safari/537.36';

  /// Read cap for Open Graph pages: `og:*` tags live in `<head>`, far below
  /// this limit, and unbounded bodies must never be buffered in full.
  static const int _maxHtmlBytes = 1024 * 1024;

  /// ASCII marker that ends the head of an HTML page; reading stops at it.
  static const String _headMarker = '</head>';

  Future<VideoLinkDraft> _resolveFromWeb(String sourceUrl) async {
    final html = await _fetchOpenGraphPage(sourceUrl);
    final og = parseOpenGraph(html);
    final title = og['og:title'] ?? og['twitter:title'];
    if (title == null || title.isEmpty) {
      throw const VideoLinkException(
        VideoLinkFailure.noMetadata,
        'No Open Graph metadata in page',
      );
    }
    final durationSeconds = _openGraphDurationSeconds(og);
    return VideoLinkDraft(
      title: title,
      author: og['article:author'],
      thumbnailUrl: og['og:image'] ?? og['og:image:url'] ?? og['twitter:image'],
      description: og['og:description'] ?? og['twitter:description'],
      durationMinutes: durationSeconds == null
          ? null
          : (durationSeconds / 60).ceil(),
      releaseDate: og['og:video:release_date'] ?? og['video:release_date'],
      sourceUrl: sourceUrl,
      sourceProvider: VideoLinkProvider.web,
    );
  }

  /// Streams [sourceUrl] and decodes the HTML, stopping as soon as the full
  /// `<head>` has been read or the response exceeds [_maxHtmlBytes].
  Future<String> _fetchOpenGraphPage(String sourceUrl) async {
    try {
      final response = await dio.get<ResponseBody>(
        sourceUrl,
        options: Options(
          responseType: ResponseType.stream,
          headers: const {'User-Agent': _desktopUserAgent},
        ),
      );
      final body = response.data;
      if (body == null) return '';
      final bytes = <int>[];
      // A few trailing bytes from the previous chunk, so a `</head>` marker
      // split across two chunks is still found without re-decoding the whole
      // (bounded) body on every iteration.
      var tail = const <int>[];
      await for (final chunk in body.stream) {
        bytes.addAll(chunk);
        if (bytes.length >= _maxHtmlBytes) break;
        final window = <int>[...tail, ...chunk];
        // Latin-1 maps bytes 1:1 to code units: the ASCII marker is
        // searchable before the stream ends.
        if (latin1
            .decode(window, allowInvalid: true)
            .toLowerCase()
            .contains(_headMarker)) {
          break;
        }
        tail = chunk.length > _headMarker.length
            ? chunk.sublist(chunk.length - _headMarker.length)
            : chunk;
      }
      return utf8.decode(bytes, allowMalformed: true);
    } on DioException catch (e) {
      throw _mapDioException(e);
    }
  }

  Future<Object?> _fetchJson(String url, Map<String, dynamic> query) async {
    try {
      final response = await dio.get<dynamic>(url, queryParameters: query);
      return response.data;
    } on DioException catch (e) {
      throw _mapDioException(e);
    }
  }

  Never _mapDioException(DioException e) {
    // oEmbed answers 400 (unknown id), 401/403 (private) or 404 (deleted).
    const notFoundCodes = {400, 401, 403, 404};
    if (notFoundCodes.contains(e.response?.statusCode)) {
      throw VideoLinkException(VideoLinkFailure.notFound, 'Video not found', e);
    }
    throw VideoLinkException(VideoLinkFailure.network, 'Request failed', e);
  }

  /// `yyyy-MM-dd` part of a date-time string, or `null`.
  static String? _datePart(String? value) {
    if (value == null) return null;
    final match = RegExp(r'^\d{4}-\d{2}-\d{2}').firstMatch(value);
    return match?.group(0);
  }

  static String _normalizeYouTube(Uri uri) {
    final host = uri.host.toLowerCase();
    String? id;
    if (host == 'youtu.be') {
      id = uri.pathSegments.where((s) => s.isNotEmpty).firstOrNull;
    } else {
      final videoParam = uri.queryParameters['v'];
      if (videoParam != null && videoParam.isNotEmpty) {
        id = videoParam;
      } else {
        final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
        if (segments.length >= 2 &&
            (segments[0] == 'shorts' ||
                segments[0] == 'embed' ||
                segments[0] == 'live' ||
                segments[0] == 'v')) {
          id = segments[1];
        }
      }
    }
    if (id == null || id.isEmpty) return uri.toString();
    return 'https://www.youtube.com/watch?v=$id';
  }

  static String _normalizeVimeo(Uri uri) {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return uri.toString();
    if (segments.length >= 2 && segments.first == 'video') {
      return 'https://vimeo.com/${segments[1]}';
    }
    if (int.tryParse(segments.first) != null) {
      return 'https://vimeo.com/${segments.first}';
    }
    return uri.toString();
  }

  static String _normalizeDailymotion(Uri uri) {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return uri.toString();
    if (segments.length >= 2 && segments.first == 'video') {
      return 'https://www.dailymotion.com/video/${segments[1]}';
    }
    return 'https://www.dailymotion.com/video/${segments.first}';
  }

  static String? _dailymotionId(String sourceUrl) {
    final segments =
        Uri.tryParse(
          sourceUrl,
        )?.pathSegments.where((s) => s.isNotEmpty).toList() ??
        const [];
    if (segments.length >= 2 && segments.first == 'video') return segments[1];
    return segments.isEmpty ? null : segments.first;
  }

  static String? _string(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  static int? _secondsToMinutes(Object? raw) {
    if (raw is! num || raw <= 0) return null;
    return (raw.toDouble() / 60).ceil();
  }

  static String? _unixSecondsToDate(Object? raw) {
    if (raw is! num || raw <= 0) return null;
    final time = DateTime.fromMillisecondsSinceEpoch(
      (raw.toDouble() * 1000).round(),
      isUtc: true,
    );
    String two(int v) => v.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)}';
  }

  static int? _openGraphDurationSeconds(Map<String, String> og) {
    final raw = og['og:video:duration'] ?? og['video:duration'];
    if (raw == null || raw.isEmpty) return null;
    final iso = parseIsoDurationToSeconds(raw);
    if (iso != null) return iso;
    final seconds = int.tryParse(raw);
    if (seconds != null && seconds > 0) return seconds;
    return null;
  }

  /// Captured value of a quoted/unquoted attribute match group.
  static String? _attrGroup(Match match) =>
      match.group(2) ?? match.group(3) ?? match.group(4);

  static const Map<String, String> _namedEntities = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': '\u00a0',
  };

  static String _decodeEntities(String input) {
    final pattern = RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z][a-zA-Z0-9]*);');
    var result = input;
    // Decode nested encodings such as `&amp;lt;` up to a small depth.
    for (var i = 0; i < 4; i++) {
      final before = result;
      result = result.replaceAllMapped(pattern, (m) {
        final raw = m.group(1)!;
        if (raw.startsWith('#x') || raw.startsWith('#X')) {
          final code = int.tryParse(raw.substring(2), radix: 16);
          if (code != null && code >= 0 && code <= 0x10FFFF) {
            return String.fromCharCode(code);
          }
        } else if (raw.startsWith('#')) {
          final code = int.tryParse(raw.substring(1));
          if (code != null && code >= 0 && code <= 0x10FFFF) {
            return String.fromCharCode(code);
          }
        } else {
          final decoded = _namedEntities[raw.toLowerCase()];
          if (decoded != null) return decoded;
        }
        return m.group(0)!;
      });
      if (result == before) break;
    }
    return result;
  }
}
