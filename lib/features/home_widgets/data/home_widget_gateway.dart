import 'dart:io' show Platform;

import 'package:home_widget/home_widget.dart';
import 'package:injectable/injectable.dart';
import 'package:mediavore/features/home_widgets/data/home_widget_snapshot.dart';

/// Writes home-screen widget payloads to the platform.
abstract class HomeWidgetGateway {
  /// Whether this host can show the home-screen widgets at all; a sync on an
  /// unsupported host is a no-op (no data read, no poster resolution).
  bool get isSupported;

  /// Pushes [payload] to the widget of [kind], then asks the launcher to
  /// re-render it.
  Future<void> update(HomeWidgetKind kind, String payload);
}

/// [HomeWidgetGateway] backed by the `home_widget` plugin.
///
/// The widgets are Android-only: elsewhere the calls are a no-op (the plugin
/// would need an app group / widget configuration that the app does not use).
@LazySingleton(as: HomeWidgetGateway)
class HomeWidgetPluginGateway implements HomeWidgetGateway {
  @override
  bool get isSupported => Platform.isAndroid;

  @override
  Future<void> update(HomeWidgetKind kind, String payload) async {
    if (!isSupported) return;
    await HomeWidget.saveWidgetData<String>(kind.key, payload);
    await HomeWidget.updateWidget(qualifiedAndroidName: kind.provider);
  }
}
