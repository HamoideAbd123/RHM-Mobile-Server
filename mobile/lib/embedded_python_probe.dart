import 'package:flutter/services.dart';

/// Debug-only bridge for the isolated embedded-Python startup proof of concept.
/// It is not the production RHM backend API.
class RhmEmbeddedPythonProbe {
  RhmEmbeddedPythonProbe._();

  static const MethodChannel _channel =
      MethodChannel('com.rhm.rhm_mobile/embedded_python');

  static Future<String> run() async {
    final result = await _channel.invokeMethod<String>('probe');
    if (result == null || result.isEmpty) {
      throw const PlatformException(
        code: 'empty_python_probe',
        message: 'Embedded Python returned an empty health result.',
      );
    }
    return result;
  }
}
