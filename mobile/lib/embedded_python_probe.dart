import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'api_client.dart';

/// Private bridge to the Android-hosted FastAPI runtime.
/// The bearer token remains in this process and is never returned to the UI.
class RhmEmbeddedPythonProbe {
  RhmEmbeddedPythonProbe._();

  static const MethodChannel _channel =
      MethodChannel('com.rhm.rhm_mobile/embedded_python');

  static String? _baseUrl;
  static String? _accessToken;

  static Future<String> run() async {
    final result = await _channel.invokeMethod<String>('probe');
    if (result == null || result.isEmpty) {
      throw PlatformException(
        code: 'empty_python_probe',
        message: 'Embedded Python returned an empty health result.',
      );
    }
    return result;
  }

  static Future<Map<String, dynamic>> startServer() async {
    final result = await _channel.invokeMapMethod<String, dynamic>('startServer');
    if (result == null || result['status'] != 'running') {
      throw PlatformException(
        code: 'embedded_server_start_failed',
        message: 'The local RHM API did not start.',
      );
    }
    _cacheConnection(result);
    return _publicStatus(result);
  }

  static Future<Map<String, dynamic>> serverStatus() async {
    final result =
        await _channel.invokeMapMethod<String, dynamic>('getServerStatus');
    if (result == null) {
      throw PlatformException(
        code: 'embedded_server_status_unavailable',
        message: 'Unable to read the local RHM API status.',
      );
    }
    _cacheConnection(result);
    return _publicStatus(result);
  }


  static Future<RhmApiClient> createApiClient() async {
    if (_baseUrl == null || _accessToken == null) {
      final status = await serverStatus();
      if (status['status'] != 'running' || _baseUrl == null || _accessToken == null) {
        await startServer();
      }
    }
    final baseUrl = _baseUrl;
    final token = _accessToken;
    if (baseUrl == null || token == null) {
      throw PlatformException(
        code: 'embedded_server_credentials_unavailable',
        message: 'The local RHM API could not establish an authenticated session.',
      );
    }
    return RhmApiClient(serverUrl: baseUrl, token: token);
  }

  static Future<Map<String, bool>> configureCloudProviders(
    Map<String, String> credentials,
  ) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'configureProviders',
      credentials,
    );
    if (result == null) {
      throw PlatformException(
        code: 'provider_configuration_failed',
        message: 'Unable to configure cloud providers in the local runtime.',
      );
    }
    return {
      'gemini': result['gemini'] == true,
      'deepseek': result['deepseek'] == true,
      'openai': result['openai'] == true,
    };
  }

  static Future<bool> configureProviderRoutingPolicy(
    bool cloudFallbackEnabled,
  ) async {
    final result = await _channel.invokeMethod<bool>(
      'configureProviderRoutingPolicy',
      cloudFallbackEnabled,
    );
    if (result == null || result != cloudFallbackEnabled) {
      throw PlatformException(
        code: 'provider_routing_policy_failed',
        message: 'Unable to configure provider routing policy in the local runtime.',
      );
    }
    return result;
  }

  static Future<int> configureDynamicProviders(
    List<Map<String, String>> profiles,
  ) async {
    final result = await _channel.invokeMethod<int>(
      'configureDynamicProviders',
      profiles,
    );
    if (result == null || result != profiles.length) {
      throw PlatformException(
        code: 'dynamic_provider_configuration_failed',
        message: 'Unable to configure custom providers in the local runtime.',
      );
    }
    return result;
  }

  static Future<Map<String, dynamic>> exportDatabaseBackup(
    String passphrase,
  ) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'exportDatabaseBackup',
      {'passphrase': passphrase},
    );
    if (result == null || result['fileName'] is! String) {
      throw PlatformException(
        code: 'database_backup_failed',
        message: 'Unable to export the encrypted local database.',
      );
    }
    _baseUrl = null;
    _accessToken = null;
    return result;
  }

  static Future<Map<String, dynamic>> restoreDatabaseBackup({
    required String sourcePath,
    required String passphrase,
  }) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'restoreDatabaseBackup',
      {
        'sourcePath': sourcePath,
        'passphrase': passphrase,
      },
    );
    if (result == null || result['restored'] != true) {
      throw PlatformException(
        code: 'database_restore_failed',
        message: 'Unable to restore the encrypted local database.',
      );
    }
    _baseUrl = null;
    _accessToken = null;
    return result;
  }

  static Future<Map<String, dynamic>> checkRuntimeEndpoint() async {
    if (_baseUrl == null || _accessToken == null) {
      await serverStatus();
    }
    final baseUrl = _baseUrl;
    final token = _accessToken;
    if (baseUrl == null || token == null) {
      throw PlatformException(
        code: 'embedded_server_not_running',
        message: 'Start the local RHM API before testing its endpoint.',
      );
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4);
    try {
      final request =
          await client.getUrl(Uri.parse('$baseUrl/api/v1/runtime'));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode != HttpStatus.ok) {
        throw PlatformException(
          code: 'embedded_server_http_${response.statusCode}',
          message: 'The local RHM API returned an unexpected status.',
        );
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic> || decoded['status'] != 'ok') {
        throw PlatformException(
          code: 'embedded_server_invalid_response',
          message: 'The local RHM API response was invalid.',
        );
      }
      return decoded;
    } on SocketException {
      throw PlatformException(
        code: 'embedded_server_unreachable',
        message: 'The local RHM API is not reachable on loopback.',
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> stopServer() async {
    await _channel.invokeMapMethod<String, dynamic>('stopServer');
    _baseUrl = null;
    _accessToken = null;
  }

  static void _cacheConnection(Map<String, dynamic> result) {
    if (result['status'] == 'running') {
      final baseUrl = result['baseUrl']?.toString();
      final token = result['token']?.toString();
      if (baseUrl != null &&
          baseUrl.startsWith('http://127.0.0.1:') &&
          token != null &&
          token.length >= 32) {
        _baseUrl = baseUrl;
        _accessToken = token;
      }
    } else {
      _baseUrl = null;
      _accessToken = null;
    }
  }

  static Map<String, dynamic> _publicStatus(Map<String, dynamic> result) {
    final safe = Map<String, dynamic>.from(result);
    safe.remove('token');
    return safe;
  }
}
