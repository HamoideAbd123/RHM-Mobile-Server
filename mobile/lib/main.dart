import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app/rhm_app.dart';
import 'server_update_notifications.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final startupWatch = Stopwatch()..start();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    debugPrint('RHM_STARTUP first_frame_ms=${startupWatch.elapsedMilliseconds}');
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
