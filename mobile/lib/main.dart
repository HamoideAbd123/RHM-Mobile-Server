import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';

import 'embedded_python_probe.dart';

import 'app/rhm_app.dart';
import 'server_update_notifications.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final startupWatch = Stopwatch()..start();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    debugPrint('RHM_STARTUP first_frame_ms=${startupWatch.elapsedMilliseconds}');
    if (kDebugMode && defaultTargetPlatform == TargetPlatform.android) {
      // Isolated runtime spike only: this probe does not import or start RHM Core.
      unawaited(Future<void>.delayed(const Duration(seconds: 1), () async {
        try {
          final result = await RhmEmbeddedPythonProbe.run();
          debugPrint('RHM_EMBEDDED_PYTHON_PROBE $result');
        } catch (error) {
          debugPrint('RHM_EMBEDDED_PYTHON_PROBE_FAILED $error');
        }
      }));
    }
    // Let the first frame settle before initializing notification plugins and
    // registering periodic work; neither operation is needed to show the UI.
    unawaited(Future<void>.delayed(const Duration(seconds: 3), () async {
      try {
        await Future.wait<void>([
          initializeRhmBackgroundNotifications(),
          RhmServerUpdateNotifications.instance.initialize(),
        ]);
      } catch (error) {
        debugPrint('RHM background notification setup failed: $error');
      }
    }));
  });
  runApp(const RhmApp());
}
