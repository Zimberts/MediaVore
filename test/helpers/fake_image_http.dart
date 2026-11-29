import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// HTTP for app-level tests on a device (integration_test): every TMDB image
/// answers a 1×1 transparent PNG, without network; any other host fails.
///
/// `flutter test` replaces `HttpClient` with a mock that never reaches the
/// network; the integration_test binding does not, so the images the app
/// loads with `NetworkImage` (TMDB posters, cast photos) would hit the real
/// image server. Install with `HttpOverrides.global = FakeImageHttpOverrides()`.
class FakeImageHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient();
}

/// Host of the TMDB images (`TmdbImageUtils`).
const String _imageHost = 'image.tmdb.org';

final List<int> _transparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
  '60e6kgAAAABJRU5ErkJggg==',
);

/// Only what `NetworkImage` uses is implemented; anything else throws.
class _FakeHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    if (url.host != _imageHost) {
      throw UnsupportedError('FakeImageHttpOverrides: no network for $url');
    }
    return _FakeRequest();
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => getUrl(url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'FakeImageHttpOverrides: HttpClient.${invocation.memberName}',
  );
}

class _FakeRequest implements HttpClientRequest {
  @override
  final HttpHeaders headers = _FakeHeaders();

  @override
  Future<HttpClientResponse> close() async => _FakeResponse();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'FakeImageHttpOverrides: HttpClientRequest.${invocation.memberName}',
  );
}

class _FakeHeaders implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'FakeImageHttpOverrides: HttpHeaders.${invocation.memberName}',
  );
}

class _FakeResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => _transparentPng.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(_transparentPng).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'FakeImageHttpOverrides: HttpClientResponse.${invocation.memberName}',
  );
}
