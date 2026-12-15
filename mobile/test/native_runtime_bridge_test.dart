import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rhm_mobile/native_runtime_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.rhm.rhm_mobile/native_runtime');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('ping validates the versioned native runtime protocol', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'ping');
      return {'status': 'ok', 'protocolVersion': 1};
    });

    expect(await RhmNativeRuntimeBridge().ping(), isTrue);
  });

  test('runtime info exposes honest integration state', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getRuntimeInfo');
      return {
        'protocolVersion': 1,
        'hostVersion': '0.1.0',
        'platform': 'android',
        'sdkInt': 29,
        'deviceAbi': 'arm64-v8a',
        'packageName': 'com.rhm.rhm_mobile.debug',
        'processUptimeMs': 1200,
        'hostStatus': 'initialized',
        'coreIntegrated': false,
        'storageIntegrated': false,
        'agentsIntegrated': false,
        'mcpIntegrated': false,
        'pythonRuntimePackaged': false,
        'runtimeServiceCount': 0,
        'runtimeServices': <Map<String, Object?>>[],
      };
    });

    final info = await RhmNativeRuntimeBridge().getRuntimeInfo();
    expect(info.protocolVersion, 1);
    expect(info.sdkInt, 29);
    expect(info.coreIntegrated, isFalse);
    expect(info.pythonRuntimePackaged, isFalse);
    expect(info.runtimeServiceCount, 0);
  });
}
