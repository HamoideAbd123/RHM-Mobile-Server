import 'package:flutter_test/flutter_test.dart';
import 'package:rhm_mobile/more_tab_availability.dart';

void main() {
  group('shouldShowMoreServerModules', () {
    test('hides server modules when a saved client is not connected', () {
      expect(
        shouldShowMoreServerModules(
          hasApiClient: true,
          connectionReady: false,
        ),
        isFalse,
      );
    });

    test('hides server modules when no client exists', () {
      expect(
        shouldShowMoreServerModules(
          hasApiClient: false,
          connectionReady: true,
        ),
        isFalse,
      );
    });

    test('shows server modules only after a confirmed connection', () {
      expect(
        shouldShowMoreServerModules(
          hasApiClient: true,
          connectionReady: true,
        ),
        isTrue,
      );
    });
  });

  test('embedded Android exposes only implemented workspace modules', () {
    const embedded = true;
    expect(
      isModuleAvailableInRuntime('projects', embeddedAndroidRuntime: embedded),
      isTrue,
    );
    expect(
      isModuleAvailableInRuntime('tasks', embeddedAndroidRuntime: embedded),
      isTrue,
    );
    expect(
      isModuleAvailableInRuntime('memories', embeddedAndroidRuntime: embedded),
      isTrue,
    );
    expect(
      isModuleAvailableInRuntime('voice', embeddedAndroidRuntime: embedded),
      isTrue,
    );
    expect(
      isModuleAvailableInRuntime('data-backup', embeddedAndroidRuntime: embedded),
      isTrue,
    );
    expect(
      isModuleAvailableInRuntime('activity', embeddedAndroidRuntime: embedded),
      isTrue,
    );
    expect(
      isModuleAvailableInRuntime('agents', embeddedAndroidRuntime: embedded),
      isTrue,
    );
    expect(
      isModuleAvailableInRuntime('agent', embeddedAndroidRuntime: embedded),
      isFalse,
    );
    expect(
      isModuleAvailableInRuntime('devices', embeddedAndroidRuntime: embedded),
      isFalse,
    );
    expect(
      isModuleAvailableInRuntime('mcp', embeddedAndroidRuntime: embedded),
      isFalse,
    );
    expect(
      isModuleAvailableInRuntime('audit', embeddedAndroidRuntime: embedded),
      isFalse,
    );
    expect(
      isModuleAvailableInRuntime('notifications', embeddedAndroidRuntime: embedded),
      isFalse,
    );
    expect(
      isModuleAvailableInRuntime('server-update', embeddedAndroidRuntime: embedded),
      isFalse,
    );
  });

  test('full RHM server retains access to advanced modules', () {
    expect(isModuleAvailableInRuntime('agent', embeddedAndroidRuntime: false), isTrue);
    expect(isModuleAvailableInRuntime('mcp', embeddedAndroidRuntime: false), isTrue);
    expect(isModuleAvailableInRuntime('devices', embeddedAndroidRuntime: false), isTrue);
    expect(isModuleAvailableInRuntime('audit', embeddedAndroidRuntime: false), isTrue);
  });
}
