import 'package:dio/dio.dart';
import 'package:mediavore/core/utils/app_version.dart';

/// Name of the [Dio] dedicated to Wikidata: the app-wide one is tuned for
/// TMDB (rate limit, retries) and app tests answer it with a fake TMDB server.
const String wikidataDioName = 'wikidata';

/// Wikidata requires a descriptive `User-Agent`; the app version keeps it
/// accurate across releases.
String get wikidataUserAgent =>
    'MediaVore/$appVersion (https://github.com/Zimberts/MediaVore)';

/// Builds the [Dio] used for Wikidata queries: bounded timeouts, the SPARQL
/// JSON accept header and the descriptive user agent Wikidata asks for.
Dio createWikidataDio() => Dio(
  BaseOptions(
    baseUrl: 'https://query.wikidata.org',
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 10),
    sendTimeout: const Duration(seconds: 10),
    headers: {
      'User-Agent': wikidataUserAgent,
      'Accept': 'application/sparql-results+json',
    },
  ),
);
