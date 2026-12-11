import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:mediavore/core/utils/json_maps.dart';

/// Desktop-like `User-Agent` so sites serve their full Open Graph tags
/// instead of a mobile or bot-blocked page (a bare `Dart/x (dart:io)`
/// header turns many pages into 403s or tag-less shells).
const String desktopUserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
    'AppleWebKit/537.36 (KHTML, like Gecko) '
    'Chrome/124.0.0.0 Safari/537.36';

/// Read cap for scraped HTML pages: `og:*` tags live in `<head>`, far below
/// this limit, and unbounded bodies must never be buffered in full.
const int defaultMaxHtmlBytes = 1024 * 1024;

/// ASCII marker that ends the head of an HTML page; reading stops at it.
const String _headMarker = '</head>';

/// Completes [input] with `https://` when it has no scheme. Inputs carrying
/// whitespace are left unchanged: `Uri` would otherwise parse a made-up
/// host out of `https://not a url`, turning garbage into a "valid" link
/// that callers would only reject after a network call.
String withHttpsScheme(String input) {
  final parsed = Uri.tryParse(input);
  if (parsed != null && parsed.hasScheme) return input;
  if (input.contains(RegExp(r'\s'))) return input;
  return 'https://$input';
}

/// Extracts the metadata of the Open Graph, Twitter-card and generic `<meta>`
/// tags of [html], as a map of `property`/`name`/`itemprop` to decoded
/// `content`.
///
/// Attribute order (`property` vs `content` first) does not matter, tags may
/// use single or double quotes, and HTML entities (named like `&amp;` and
/// numeric like `&#39;` / `&#x27;`) are decoded. Keys are lowercased; the
/// first occurrence wins.
Map<String, String> parseMetaTags(String html) {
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
    metas.putIfAbsent(key, () => decodeHtmlEntities(raw));
  }
  return metas;
}

/// Extracts every `application/ld+json` JSON-LD document of [html] into a
/// flat list of JSON objects.
///
/// Top-level arrays and `@graph` nodes are flattened into their elements;
/// blocks that are not valid JSON or that are not objects are skipped.
List<Map<String, Object?>> extractJsonLd(String html) {
  final nodes = <Map<String, Object?>>[];
  final scriptTag = RegExp(
    r'<script[^>]*application/ld\+json[^>]*>(.*?)</script>',
    caseSensitive: false,
    dotAll: true,
  );
  for (final match in scriptTag.allMatches(html)) {
    final raw = match.group(1)?.trim() ?? '';
    if (raw.isEmpty) continue;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      // Tolerate broken JSON-LD blocks instead of failing the whole page.
      continue;
    }
    final list = jsonObjectList(decoded);
    if (list.isNotEmpty) {
      nodes.addAll(list);
      continue;
    }
    final object = jsonObject(decoded);
    if (object == null) continue;
    final graph = jsonObjectList(object['@graph']);
    if (graph.isNotEmpty) {
      nodes.addAll(graph);
    } else {
      nodes.add(object);
    }
  }
  return nodes;
}

/// Streams [url] with a desktop [User-Agent] and decodes the HTML, stopping
/// as soon as the full `<head>` has been read (when [stopAtHeadEnd]) or the
/// response exceeds [maxBytes].
///
/// Does not catch `DioException`: callers map HTTP errors to their own
/// exception types.
Future<String> fetchHtmlPage(
  Dio dio,
  String url, {
  bool stopAtHeadEnd = true,
  int maxBytes = defaultMaxHtmlBytes,
}) async {
  final response = await dio.get<ResponseBody>(
    url,
    options: Options(
      responseType: ResponseType.stream,
      headers: const {'User-Agent': desktopUserAgent},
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
    if (bytes.length >= maxBytes) break;
    if (stopAtHeadEnd) {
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
  }
  return utf8.decode(bytes, allowMalformed: true);
}

/// Decodes the HTML entities of [input], both named (`&amp;`, `&nbsp;`) and
/// numeric (`&#39;`, `&#x27;`), up to a small depth for nested encodings such
/// as `&amp;lt;`.
String decodeHtmlEntities(String input) {
  final pattern = RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z][a-zA-Z0-9]*);');
  var result = input;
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

/// Captured value of a quoted/unquoted attribute match group.
String? _attrGroup(Match match) =>
    match.group(2) ?? match.group(3) ?? match.group(4);

const Map<String, String> _namedEntities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': '\u00a0',
};
