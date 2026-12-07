import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Builds the camera view of [showCodeScanner]; calls `onCode` with each
/// decoded value. Tests replace it, the camera being unavailable there.
typedef CodeScannerBuilder =
    Widget Function(BuildContext context, ValueChanged<String> onCode);

/// Opens the camera in a sheet to scan a code. Completes with the value
/// returned by [accept] for the first accepted code, or `null` when closed.
///
/// [accept] receives each raw decoded code: it returns `null` to keep
/// scanning, or the value to complete with. [formats] restricts the decoded
/// barcode formats (all when `null`); books are read as EAN-13. [builder]
/// replaces the camera view, so the camera is never needed in tests.
Future<String?> showCodeScanner(
  BuildContext context, {
  required String title,
  required String hint,
  required String? Function(String code) accept,
  CodeScannerBuilder? builder,
  List<BarcodeFormat>? formats,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      var done = false;
      void onCode(String code) {
        if (done) return;
        final accepted = accept(code);
        if (accepted == null) return;
        done = true;
        Navigator.pop(context, accepted);
      }

      return SizedBox(
        height: MediaQuery.of(context).size.height * 0.8,
        child: Column(
          children: [
            AppBar(
              title: Text(title),
              leading: IconButton(
                icon: const Icon(Icons.close),
                tooltip: context.l10n.commonClose,
                onPressed: () => Navigator.pop(context),
              ),
            ),
            Expanded(
              child: builder != null
                  ? builder(context, onCode)
                  : _CameraScanner(
                      formats: formats,
                      onDetect: (capture) {
                        for (final barcode in capture.barcodes) {
                          final code = barcode.rawValue;
                          if (code != null) onCode(code);
                        }
                      },
                    ),
            ),
            Padding(padding: const EdgeInsets.all(24), child: Text(hint)),
          ],
        ),
      );
    },
  );
}

/// [MobileScanner] view that owns its controller when [formats] restrict the
/// decoded formats (an externally provided controller would not be disposed).
class _CameraScanner extends StatefulWidget {
  const _CameraScanner({this.formats, required this.onDetect});

  final List<BarcodeFormat>? formats;
  final void Function(BarcodeCapture capture) onDetect;

  @override
  State<_CameraScanner> createState() => _CameraScannerState();
}

class _CameraScannerState extends State<_CameraScanner> {
  MobileScannerController? _controller;

  @override
  void initState() {
    super.initState();
    final formats = widget.formats;
    if (formats != null) {
      _controller = MobileScannerController(formats: formats);
    }
  }

  @override
  void dispose() {
    unawaited(_controller?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MobileScanner(controller: _controller, onDetect: widget.onDetect);
  }
}
