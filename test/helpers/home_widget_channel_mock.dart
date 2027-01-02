import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mocks the `home_widget` plugin channels so a widget test can pump a page
/// that listens to `HomeWidget.widgetClicked` and reads the initial launch
/// (`MainPage`) without hitting `MissingPluginException`.
///
/// The `initiallyLaunchedFromHomeWidget` platform call answers [initialLaunch]
/// (the URI the app was started from, or `null` for "not from a widget").
/// Push widget URIs on the returned controller to simulate a tap on a widget:
/// they are delivered through `HomeWidget.widgetClicked`, one per tap.
///
/// Call it **from inside the `testWidgets` body, before `pumpWidget`**:
/// `setMockStreamHandler` creates its internal controllers in the caller's
/// zone, and only a mock born in the FakeAsync zone can deliver events to the
/// app while the test is running (a mock installed in `setUp` gets stuck on a
/// real-zone microtask and clicks never arrive).
StreamController<String> mockHomeWidgetChannels({String? initialLaunch}) {
  const messages = MethodChannel('home_widget');
  const events = EventChannel('home_widget/updates');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final clicks = StreamController<String>.broadcast();
  StreamSubscription<String>? forward;
  messenger.setMockMethodCallHandler(
    messages,
    (call) async =>
        call.method == 'initiallyLaunchedFromHomeWidget' ? initialLaunch : null,
  );
  messenger.setMockStreamHandler(
    events,
    MockStreamHandler.inline(
      onListen: (arguments, sink) {
        forward = clicks.stream.listen(sink.success);
      },
      onCancel: (arguments) {
        unawaited(forward?.cancel());
      },
    ),
  );
  addTearDown(() {
    messenger.setMockMethodCallHandler(messages, null);
    messenger.setMockStreamHandler(events, null);
  });
  return clicks;
}
