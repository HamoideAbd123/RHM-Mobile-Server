import 'package:flutter/services.dart';

class RhmNativeRuntimeInfo {
  const RhmNativeRuntimeInfo({
    required this.protocolVersion,
    required this.hostVersion,
    required this.platform,
    required this.sdkInt,
    required this.deviceAbi,
    required this.packageName,
    required this.processUptimeMs,
    required this.hostStatus,
    required this.coreIntegrated,
    required this.storageIntegrated,
    required this.agentsIntegrated,
    required this.mcpIntegrated,
    required this.pythonRuntimePackaged,
    required this.runtimeServiceCount,
  });

  final int protocolVersion;
  final String hostVersion;
  final String platform;
  final int sdkInt;
  final String deviceAbi;
  final String packageName;
  final int processUptimeMs;
  final String hostStatus;
  final bool coreIntegrated;
  final bool storageIntegrated;
  final bool agentsIntegrated;
  final bool mcpIntegrated;
  final bool pythonRuntimePackaged;
  final int runtimeServiceCount;

  factory RhmNativeRuntimeInfo.fromMap(Map<Object?, Object?> map) {
    return RhmNativeRuntimeInfo(
      protocolVersion: map['protocolVersion'] as int? ?? 0,
      hostVersion: map['hostVersion']?.toString() ?? 'unknown',
      platform: map['platform']?.toString() ?? 'unknown',
      sdkInt: map['sdkInt'] as int? ?? 0,
      deviceAbi: map['deviceAbi']?.toString() ?? 'unknown',
      packageName: map['packageName']?.toString() ?? 'unknown',
      processUptimeMs: map['processUptimeMs'] as int? ?? 0,
      hostStatus: map['hostStatus']?.toString() ?? 'unknown',
      coreIntegrated: map['coreIntegrated'] == true,
      storageIntegrated: map['storageIntegrated'] == true,
      agentsIntegrated: map['agentsIntegrated'] == true,
      mcpIntegrated: map['mcpIntegrated'] == true,
      pythonRuntimePackaged: map['pythonRuntimePackaged'] == true,
      runtimeServiceCount: map['runtimeServiceCount'] as int? ?? 0,
    );
  }
}

class RhmNativeRuntimeBridge {
  static const MethodChannel _channel =
      MethodChannel('com.rhm.rhm_mobile/native_runtime');

  Future<bool> ping() async {
    final response = await _channel.invokeMapMethod<String, dynamic>('ping');
    return response?['status'] == 'ok' &&
        response?['protocolVersion'] == 1;
  }

  Future<RhmNativeRuntimeInfo> getRuntimeInfo() async {
    final response =
        await _channel.invokeMapMethod<Object?, Object?>('getRuntimeInfo');
    if (response == null) {
      throw PlatformException(
        code: 'empty_runtime_response',
        message: 'Android runtime host returned no diagnostic data.',
      );
    }
    return RhmNativeRuntimeInfo.fromMap(response);
  }
}
