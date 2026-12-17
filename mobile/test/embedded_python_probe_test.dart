import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:rhm_mobile/embedded_python_probe.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.rhm.rhm_mobile/embedded_python');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('starts embedded FastAPI and never returns its bearer token', () async {
    const secret = 'test-token-that-must-not-be-exposed-to-widgets';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'startServer');
      return <String, Object?>{
        'status': 'running',
        'host': '127.0.0.1',
        'port': 8765,
        'storage': 'sqlite',
        'coreSchemaRevision': '0001_initial',
        'baseUrl': 'http://127.0.0.1:8765',
        'token': secret,
      };
    });

    final result = await RhmEmbeddedPythonProbe.startServer();

    expect(result['status'], 'running');
    expect(result['host'], '127.0.0.1');
    expect(result['coreSchemaRevision'], '0001_initial');
    expect(result.containsKey('token'), isFalse);
  });

  test('reads a stopped embedded server status', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getServerStatus');
      return <String, Object?>{
        'status': 'stopped',
        'host': '127.0.0.1',
        'port': 8765,
        'storage': 'sqlite',
        'coreSchemaRevision': 'unavailable',
      };
    });

    final result = await RhmEmbeddedPythonProbe.serverStatus();

    expect(result['status'], 'stopped');
    expect(result.containsKey('token'), isFalse);
  });


  test('hands cloud credentials through the private bridge without echoing them', () async {
    const key = 'test-provider-key-123';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'configureProviders');
      expect(call.arguments, {'openai': key});
      return <String, Object?>{
        'gemini': false,
        'deepseek': false,
        'openai': true,
      };
    });

    final configured = await RhmEmbeddedPythonProbe.configureCloudProviders(
      {'openai': key},
    );

    expect(configured, {
      'gemini': false,
      'deepseek': false,
      'openai': true,
    });
    expect(configured.toString(), isNot(contains(key)));
  });

  test('passes custom provider credentials through the private bridge without echoing them', () async {
    const key = 'test-custom-provider-secret-that-must-not-return';
    final profile = <String, String>{
      'provider_id': 'custom_acme',
      'display_name': 'Acme AI',
      'base_url': 'https://api.acme.example/v1',
      'protocol': 'openai_compatible',
      'api_key': key,
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'configureDynamicProviders');
      expect(call.arguments, [profile]);
      return 1;
    });

    final configured = await RhmEmbeddedPythonProbe.configureDynamicProviders(
      [profile],
    );

    expect(configured, 1);
    expect(configured.toString(), isNot(contains(key)));
  });

  test('stops embedded FastAPI through the dedicated method channel', () async {
    var called = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'stopServer');
      called = true;
      return <String, Object?>{'status': 'stopped'};
    });

    await RhmEmbeddedPythonProbe.stopServer();

    expect(called, isTrue);
  });
}
