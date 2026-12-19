import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rhm_mobile/update_service.dart';

const _repository = 'https://github.com/HamoideAbd123/RHM-Mobile-Server';
const _releaseTag = 'v0.1.5';

List<int> _apkBytes() => [
  0x50, 0x4b, 0x03, 0x04, 0x14, 0x00, 0x00, 0x00,
  0x08, 0x00, 0x44, 0x41, 0x54, 0x41, 0x2d, 0x52,
  0x48, 0x4d, 0x2d, 0x41, 0x50, 0x4b,
];

String _checksum(List<int> bytes) => sha256.convert(bytes).toString();

String _fakeManifestSignature() =>
    base64Encode(List<int>.filled(256, 1));

List<int> _manifestBytes(
  List<int> bytes,
  String tag, {
  String? digestOverride,
  String platform = 'android',
  String abi = 'arm64-v8a',
  String channel = 'stable',
  String minimumAppVersion = '0.1.4',
  List<Object?> dependencies = const [],
}) {
  final version = tag.replaceFirst(RegExp(r'^[vV]'), '');
  return utf8.encode(jsonEncode({
    'abi': abi,
    'apk': {
      'name': 'app-release.apk',
      'sha256': digestOverride ?? _checksum(bytes),
      'size': bytes.length,
    },
    'channel': channel,
    'dependencies': dependencies,
    'minimum_app_version': minimumAppVersion,
    'package_name': 'com.rhm.rhm_mobile',
    'platform': platform,
    'schema_version': 1,
    'tag_name': tag,
    'version': version,
  }));
}

http.Response _manifestResponse(
  http.Request request,
  List<int> apkBytes,
  String tag, {
  String? digestOverride,
  String platform = 'android',
  String abi = 'arm64-v8a',
  String channel = 'stable',
  String minimumAppVersion = '0.1.4',
  List<Object?> dependencies = const [],
}) {
  final body = _manifestBytes(
    apkBytes,
    tag,
    digestOverride: digestOverride,
    platform: platform,
    abi: abi,
    channel: channel,
    minimumAppVersion: minimumAppVersion,
    dependencies: dependencies,
  );
  return http.Response.bytes(
    body,
    200,
    request: request,
    headers: {'content-length': body.length.toString()},
  );
}

http.Response _signatureResponse(http.Request request) {
  final signature = _fakeManifestSignature();
  return http.Response(
    signature,
    200,
    request: request,
    headers: {'content-length': signature.length.toString()},
  );
}

Map<String, dynamic> stableRelease({
  String tag = _releaseTag,
  bool draft = false,
  bool prerelease = false,
  String? htmlUrl,
  String? apkUrl,
  String? checksumUrl,
  List<Map<String, dynamic>>? assets,
}) {
  final releasePath = '$_repository/releases/tag/$tag';
  return {
    'tag_name': tag,
    'draft': draft,
    'prerelease': prerelease,
    'name': 'RHM 0.1.5',
    'body': '## What is new?\n- Independent verified updates.',
    'published_at': '2026-11-21T20:00:00Z',
    'html_url': htmlUrl ?? releasePath,
    'assets': assets ??
        [
          {
            'id': 501,
            'name': 'app-release.apk',
            'size': 2048,
            'browser_download_url': apkUrl ??
                '$_repository/releases/download/$tag/app-release.apk',
          },
          {
            'id': 502,
            'name': 'app-release.apk.sha256',
            'size': 84,
            'browser_download_url': checksumUrl ??
                '$_repository/releases/download/$tag/app-release.apk.sha256',
          },
          {
            'id': 503,
            'name': 'app-release.manifest.json',
            'size': 512,
            'browser_download_url':
                '$_repository/releases/download/$tag/app-release.manifest.json',
          },
          {
            'id': 504,
            'name': 'app-release.manifest.json.sig',
            'size': _fakeManifestSignature().length,
            'browser_download_url':
                '$_repository/releases/download/$tag/app-release.manifest.json.sig',
          },
        ],
  };
}

Map<String, dynamic> _releaseForApk(
  List<int> bytes,
  String checksumText, {
  String tag = 'v0.1.6',
  String platform = 'android',
  String abi = 'arm64-v8a',
  String channel = 'stable',
  String minimumAppVersion = '0.1.4',
  List<Object?> dependencies = const [],
}) {
  final release = stableRelease(tag: tag);
  final assets = release['assets'] as List<Map<String, dynamic>>;
  assets[0]['size'] = bytes.length;
  assets[1]['size'] = utf8.encode(checksumText).length;
  assets[2]['size'] = _manifestBytes(
    bytes,
    tag,
    platform: platform,
    abi: abi,
    channel: channel,
    minimumAppVersion: minimumAppVersion,
    dependencies: dependencies,
  ).length;
  assets[3]['size'] = _fakeManifestSignature().length;
  release['body'] = 'Verified RHM mobile update.';
  return release;
}

class _StreamedResponseClient extends http.BaseClient {
  _StreamedResponseClient(this.onSend);

  final Future<http.StreamedResponse> Function(http.BaseRequest request) onSend;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => onSend(request);

  @override
  void close() {}
}

class _RedirectedResponseClient extends http.BaseClient {
  _RedirectedResponseClient({
    required this.finalUri,
    required this.body,
  });

  final Uri finalUri;
  final List<int> body;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      Stream<List<int>>.value(body),
      200,
      request: http.Request(request.method, finalUri),
      headers: {'content-length': body.length.toString()},
      contentLength: body.length,
    );
  }

  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const signerChannel = MethodChannel('com.rhm.rhm_mobile/embedded_python');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(signerChannel, (call) async {
      if (call.method == 'verifyReleaseManifest' ||
          call.method == 'verifyUpdateSigner' ||
          call.method == 'isWifiConnected') {
        return true;
      }
      throw MissingPluginException('Unsupported update-signing method: ${call.method}');
    });
  });

  group('RhmUpdateService signed manifest metadata', () {
    test('parses the manifest and detached signature asset metadata', () {
      final update = RhmUpdateService.parseRelease(
        stableRelease(),
        currentVersion: '0.1.4',
      )!;
      expect(update.manifestDownloadUri.pathSegments.last, 'app-release.manifest.json');
      expect(update.signatureDownloadUri.pathSegments.last, 'app-release.manifest.json.sig');
      expect(update.manifestSize, greaterThan(0));
      expect(update.signatureSize, _fakeManifestSignature().length);
    });

    test('rejects a stable release missing its signed manifest or signature', () {
      final release = stableRelease();
      (release['assets'] as List<Map<String, dynamic>>).removeWhere(
        (asset) => asset['name'] == 'app-release.manifest.json.sig',
      );
      expect(
        () => RhmUpdateService.parseRelease(
          release,
          currentVersion: '0.1.4',
        ),
        throwsFormatException,
      );
    });
  });

  group('RhmUpdateService installed signer preflight', () {
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(signerChannel, null);
    });

    test('accepts only an APK confirmed compatible by Android', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(signerChannel, (call) async {
        expect(call.method, 'verifyUpdateSigner');
        expect(call.arguments, {'apkPath': '/private/rhm-update.apk'});
        return true;
      });
      final updater = RhmUpdateService(
        httpClient: MockClient((_) async => http.Response('', 200)),
      );

      await expectLater(
        updater.verifyInstalledSigningIdentity('/private/rhm-update.apk'),
        completes,
      );
      updater.close();
    });

    test('rejects a different package or incompatible signing lineage', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(signerChannel, (_) async => false);
      final updater = RhmUpdateService(
        httpClient: MockClient((_) async => http.Response('', 200)),
      );

      await expectLater(
        updater.verifyInstalledSigningIdentity('/private/wrong.apk'),
        throwsA(isA<RhmUpdateException>().having(
          (error) => error.message,
          'message',
          contains('لا تتوافق'),
        )),
      );
      updater.close();
    });

    test('fails closed when Android signer verification is unavailable', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(signerChannel, (_) async {
        throw PlatformException(code: 'verification_failed');
      });
      final updater = RhmUpdateService(
        httpClient: MockClient((_) async => http.Response('', 200)),
      );

      await expectLater(
        updater.verifyInstalledSigningIdentity('/private/update.apk'),
        throwsA(isA<RhmUpdateException>()),
      );
      updater.close();
    });
  });

  group('RhmUpdateService.isNewerVersion', () {
    test('detects newer stable versions with or without a v prefix', () {
      expect(RhmUpdateService.isNewerVersion('v0.1.2', '0.1.1'), isTrue);
      expect(RhmUpdateService.isNewerVersion('0.2.0', '0.1.9'), isTrue);
      expect(RhmUpdateService.isNewerVersion('0.1.7', '0.1.6'), isTrue);
    });

    test('rejects same or older versions', () {
      expect(RhmUpdateService.isNewerVersion('0.1.1', '0.1.1'), isFalse);
      expect(RhmUpdateService.isNewerVersion('0.1.0', '0.1.1'), isFalse);
    });

    test('rejects malformed versions instead of coercing them to zero', () {
      expect(RhmUpdateService.isNewerVersion('latest', '0.1.1'), isFalse);
      expect(RhmUpdateService.isNewerVersion('0.2', '0.1.1'), isFalse);
    });
  });

  group('RhmUpdateService.parseRelease', () {
    test('parses a newer stable release from the dedicated mobile repository', () {
      final update = RhmUpdateService.parseRelease(
        stableRelease(),
        currentVersion: '0.1.4',
      );

      expect(update, isNotNull);
      expect(update!.version, '0.1.5');
      expect(update.tagName, 'v0.1.5');
      expect(update.apkDownloadUri.pathSegments.last, 'app-release.apk');
      expect(
        update.checksumDownloadUri.pathSegments.last,
        'app-release.apk.sha256',
      );
      expect(update.apkSize, 2048);
      expect(update.manifestDownloadUri.pathSegments.last, 'app-release.manifest.json');
      expect(update.signatureDownloadUri.pathSegments.last, 'app-release.manifest.json.sig');
      expect(update.releaseNotes, contains('Independent verified updates'));
      expect(update.publishedAt, DateTime.utc(2026, 11, 21, 20));
      expect(update.releaseUrl, contains('/releases/tag/v0.1.5'));
    });

    test('returns null when the installed version is current', () {
      expect(
        RhmUpdateService.parseRelease(
          stableRelease(tag: 'v0.1.5'),
          currentVersion: '0.1.5',
        ),
        isNull,
      );
    });

    test('rejects draft and prerelease metadata', () {
      expect(
        () => RhmUpdateService.parseRelease(
          stableRelease(draft: true),
          currentVersion: '0.1.4',
        ),
        throwsFormatException,
      );
      expect(
        () => RhmUpdateService.parseRelease(
          stableRelease(prerelease: true),
          currentVersion: '0.1.4',
        ),
        throwsFormatException,
      );
    });

    test('rejects malformed tags and missing release assets', () {
      expect(
        () => RhmUpdateService.parseRelease(
          stableRelease(tag: 'latest'),
          currentVersion: '0.1.4',
        ),
        throwsFormatException,
      );
      expect(
        () => RhmUpdateService.parseRelease(
          stableRelease(assets: const []),
          currentVersion: '0.1.4',
        ),
        throwsFormatException,
      );
    });

    test('rejects an untrusted release page and asset host', () {
      expect(
        () => RhmUpdateService.parseRelease(
          stableRelease(htmlUrl: 'https://example.com/releases/tag/v0.1.5'),
          currentVersion: '0.1.4',
        ),
        throwsFormatException,
      );
      expect(
        () => RhmUpdateService.parseRelease(
          stableRelease(
            apkUrl: 'https://example.com/app-release.apk',
          ),
          currentVersion: '0.1.4',
        ),
        throwsFormatException,
      );
    });

    test('rejects duplicate, malformed and oversized release assets', () {
      expect(
        () => RhmUpdateService.parseRelease(
          stableRelease(
            assets: [
              {
                'name': 'app-release.apk',
                'size': 2048,
                'browser_download_url':
                    '$_repository/releases/download/v0.1.5/app-release.apk',
              },
              {
                'name': 'app-release.apk',
                'size': 2048,
                'browser_download_url':
                    '$_repository/releases/download/v0.1.5/app-release.apk',
              },
              {
                'name': 'app-release.apk.sha256',
                'size': 84,
                'browser_download_url':
                    '$_repository/releases/download/v0.1.5/app-release.apk.sha256',
              },
              {
                'name': 'app-release.manifest.json',
                'size': 512,
                'browser_download_url':
                    '$_repository/releases/download/v0.1.5/app-release.manifest.json',
              },
              {
                'name': 'app-release.manifest.json.sig',
                'size': 344,
                'browser_download_url':
                    '$_repository/releases/download/v0.1.5/app-release.manifest.json.sig',
              },
            ],
          ),
          currentVersion: '0.1.4',
        ),
        throwsFormatException,
      );
      expect(
        () => RhmUpdateService.parseRelease(
          stableRelease(
            assets: [
              {
                'name': 'app-release.apk',
                'size': 200 * 1024 * 1024,
                'browser_download_url':
                    '$_repository/releases/download/v0.1.5/app-release.apk',
              },
              {
                'name': 'app-release.apk.sha256',
                'size': 84,
                'browser_download_url':
                    '$_repository/releases/download/v0.1.5/app-release.apk.sha256',
              },
            ],
          ),
          currentVersion: '0.1.4',
        ),
        throwsFormatException,
      );
    });
  });

  group('RhmUpdateService GitHub transport', () {
    test('checks GitHub Releases directly without a backend token', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url, RhmUpdateService.latestReleaseApiUri);
        expect(request.headers.containsKey('authorization'), isFalse);
        expect(request.headers['accept'], 'application/vnd.github+json');
        return http.Response(
          jsonEncode(stableRelease()),
          200,
          request: request,
        );
      });
      final updater = RhmUpdateService(httpClient: client);

      final update = await updater.checkForUpdate(currentVersion: '0.1.4');

      expect(update?.version, '0.1.5');
      updater.close();
    });

    test('treats a missing latest stable release as no published release', () async {
      final client = MockClient((request) async => http.Response(
            jsonEncode({'message': 'Not Found'}),
            404,
            request: request,
          ));
      final updater = RhmUpdateService(httpClient: client);

      await expectLater(
        updater.checkForUpdate(currentVersion: '0.1.4'),
        throwsA(isA<RhmUpdateException>()),
      );
      updater.close();
    });
  });

  group('RhmUpdateService Wi-Fi-only APK download guard', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('rhm-wifi-update-test-');
    });

    tearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });

    test('fails closed before making a request when Wi-Fi is not confirmed', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\\n';
      final update = RhmUpdateService.parseRelease(
        _releaseForApk(bytes, checksumText),
        currentVersion: '0.1.5',
      )!;
      final requests = <Uri>[];
      final client = MockClient((request) async {
        requests.add(request.url);
        fail('Wi-Fi must be confirmed before any download request.');
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(signerChannel, (call) async {
        if (call.method == 'isWifiConnected') return false;
        return true;
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      await expectLater(
        updater.downloadVerifiedApk(update, wifiOnly: true),
        throwsA(
          isA<RhmUpdateException>().having(
            (error) => error.message,
            'message',
            contains('Wi-Fi'),
          ),
        ),
      );

      expect(requests, isEmpty);
      expect(await directory.exists(), isFalse);
      updater.close();
    });

    test('stops accepting APK chunks when Wi-Fi is no longer confirmed', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\\n';
      final update = RhmUpdateService.parseRelease(
        _releaseForApk(bytes, checksumText),
        currentVersion: '0.1.5',
      )!;
      var wifiChecks = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(signerChannel, (call) async {
        if (call.method == 'isWifiConnected') {
          wifiChecks++;
          return wifiChecks == 1;
        }
        return true;
      });
      final client = MockClient((request) async {
        if (request.url == update.checksumDownloadUri) {
          return http.Response(checksumText, 200, request: request);
        }
        if (request.url == update.apkDownloadUri) {
          return http.Response.bytes(bytes, 200, request: request);
        }
        fail('Unexpected request while testing Wi-Fi enforcement: ${request.url}');
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      await expectLater(
        updater.downloadVerifiedApk(update, wifiOnly: true),
        throwsA(isA<RhmUpdateException>()),
      );

      expect(wifiChecks, greaterThanOrEqualTo(2));
      final files = await directory.list().toList();
      expect(
        files.any((file) => file.path.endsWith('.apk') && !file.path.endsWith('.apk.part')),
        isFalse,
      );
      updater.close();
    });
  });

  group('RhmUpdateService verified streamed downloads', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('rhm-update-test-');
    });

    tearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });

    test('rejects a GitHub asset redirect using a nonstandard HTTPS port', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\n';
      final release = _releaseForApk(bytes, checksumText);
      final update = RhmUpdateService.parseRelease(
        release,
        currentVersion: '0.1.5',
      )!;
      final client = _RedirectedResponseClient(
        finalUri: Uri.parse(
          'https://release-assets.githubusercontent.com:8443/assets/app-release.apk.sha256',
        ),
        body: utf8.encode(checksumText),
      );
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      await expectLater(
        updater.downloadVerifiedApk(update),
        throwsA(isA<RhmUpdateException>()),
      );
      expect(await directory.list().isEmpty, isTrue);
      updater.close();
    });

    test('rejects an untrusted intermediate redirect before contacting that host', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\n';
      final update = RhmUpdateService.parseRelease(
        _releaseForApk(bytes, checksumText),
        currentVersion: '0.1.5',
      )!;
      final contacted = <Uri>[];
      final client = MockClient((request) async {
        contacted.add(request.url);
        if (request.url == update.checksumDownloadUri) {
          return http.Response(
            '',
            302,
            request: request,
            headers: {
              'location': 'https://attacker.example/collect',
            },
          );
        }
        fail('The updater must reject the redirect before contacting ${request.url}.');
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      await expectLater(
        updater.downloadVerifiedApk(update),
        throwsA(isA<RhmUpdateException>()),
      );
      expect(contacted, [update.checksumDownloadUri]);
      expect(await directory.list().isEmpty, isTrue);
      updater.close();
    });

    test('rejects an allowlisted CDN on a nonstandard redirect port before contact', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\n';
      final update = RhmUpdateService.parseRelease(
        _releaseForApk(bytes, checksumText),
        currentVersion: '0.1.5',
      )!;
      final blockedUri = Uri.parse(
        'https://release-assets.githubusercontent.com:8443/rhm-test/checksum',
      );
      final contacted = <Uri>[];
      final client = MockClient((request) async {
        contacted.add(request.url);
        if (request.url == update.checksumDownloadUri) {
          return http.Response(
            '',
            302,
            request: request,
            headers: {'location': blockedUri.toString()},
          );
        }
        fail('A nonstandard-port redirect must be rejected before contact: ${request.url}');
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      await expectLater(
        updater.downloadVerifiedApk(update),
        throwsA(isA<RhmUpdateException>()),
      );
      expect(contacted, [update.checksumDownloadUri]);
      expect(await directory.list().isEmpty, isTrue);
      updater.close();
    });

    test('follows a redirect only when every target host is allowlisted', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\n';
      final update = RhmUpdateService.parseRelease(
        _releaseForApk(bytes, checksumText),
        currentVersion: '0.1.5',
      )!;
      final cdnUri = Uri.https(
        'release-assets.githubusercontent.com',
        '/rhm-test/checksum',
      );
      final contacted = <Uri>[];
      final client = MockClient((request) async {
        contacted.add(request.url);
        if (request.url == update.checksumDownloadUri) {
          return http.Response(
            '',
            302,
            request: request,
            headers: {'location': cdnUri.toString()},
          );
        }
        if (request.url == cdnUri) {
          return http.Response(checksumText, 200, request: request);
        }
        if (request.url == update.manifestDownloadUri) {
          return _manifestResponse(request, bytes, update.tagName);
        }
        if (request.url == update.signatureDownloadUri) {
          return _signatureResponse(request);
        }
        if (request.url == update.apkDownloadUri) {
          return http.Response.bytes(bytes, 200, request: request);
        }
        fail('Unexpected update request: ${request.url}');
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      final apk = await updater.downloadVerifiedApk(update);

      expect(await apk.readAsBytes(), Uint8List.fromList(bytes));
      expect(contacted.take(2).toList(), [update.checksumDownloadUri, cdnUri]);
      updater.close();
    });

    test('maps checksum stream socket errors to a safe updater message', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\n';
      final update = RhmUpdateService.parseRelease(
        _releaseForApk(bytes, checksumText),
        currentVersion: '0.1.5',
      )!;
      final client = _StreamedResponseClient((request) async {
        if (request.url == update.checksumDownloadUri) {
          return http.StreamedResponse(
            Stream<List<int>>.error(const SocketException('private socket detail')),
            200,
            request: request,
          );
        }
        fail('Unexpected update request: ${request.url}');
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      await expectLater(
        updater.downloadVerifiedApk(update),
        throwsA(
          isA<RhmUpdateException>().having(
            (error) => error.message,
            'message',
            isNot(contains('private socket detail')),
          ),
        ),
      );
      updater.close();
    });

    test('cancels safely while the signed manifest is being fetched', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\n';
      final update = RhmUpdateService.parseRelease(
        _releaseForApk(bytes, checksumText),
        currentVersion: '0.1.5',
      )!;
      final manifestRequested = Completer<void>();
      final releaseManifestResponse = Completer<http.Response>();
      final client = MockClient((request) async {
        if (request.url == update.checksumDownloadUri) {
          return http.Response(checksumText, 200, request: request);
        }
        if (request.url == update.manifestDownloadUri) {
          manifestRequested.complete();
          return releaseManifestResponse.future;
        }
        if (request.url == update.signatureDownloadUri) {
          return _signatureResponse(request);
        }
        if (request.url == update.apkDownloadUri) {
          return http.Response.bytes(bytes, 200, request: request);
        }
        fail('Unexpected update request: ${request.url}');
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      final pendingDownload = updater.downloadVerifiedApk(update);
      await manifestRequested.future;
      await updater.cancelDownload();
      releaseManifestResponse.complete(
        _manifestResponse(
          http.Request('GET', update.manifestDownloadUri),
          bytes,
          update.tagName,
        ),
      );

      await expectLater(
        pendingDownload,
        throwsA(isA<RhmUpdateCancelledException>()),
      );
      expect(
        await File('${directory.path}/rhm-update-0.1.6.apk').exists(),
        isFalse,
      );
      updater.close();
    });

    test('maps mid-download socket errors and keeps the verified-size partial for resume', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\n';
      final update = RhmUpdateService.parseRelease(
        _releaseForApk(bytes, checksumText),
        currentVersion: '0.1.5',
      )!;
      final partialBytes = bytes.sublist(0, 8);
      final client = _StreamedResponseClient((request) async {
        if (request.url == update.checksumDownloadUri) {
          final checksumBytes = utf8.encode(checksumText);
          return http.StreamedResponse(
            Stream<List<int>>.value(checksumBytes),
            200,
            request: request,
            headers: {'content-length': checksumBytes.length.toString()},
            contentLength: checksumBytes.length,
          );
        }
        if (request.url == update.apkDownloadUri) {
          Stream<List<int>> brokenBody() async* {
            yield partialBytes;
            throw const SocketException('private download socket detail');
          }

          return http.StreamedResponse(
            brokenBody(),
            200,
            request: request,
            headers: {'content-length': bytes.length.toString()},
            contentLength: bytes.length,
          );
        }
        fail('Unexpected update request: ${request.url}');
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      await expectLater(
        updater.downloadVerifiedApk(update),
        throwsA(
          isA<RhmUpdateException>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('استكمال'),
              isNot(contains('private download socket detail')),
            ),
          ),
        ),
      );
      final partial = File(
        '${directory.path}/rhm-update-${update.version}.apk.part',
      );
      expect(await partial.readAsBytes(), partialBytes);
      updater.close();
    });

    test('streams APK to disk, reports progress and verifies SHA-256', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\n';
      final release = _releaseForApk(bytes, checksumText);
      final update = RhmUpdateService.parseRelease(
        release,
        currentVersion: '0.1.5',
      )!;
      final client = MockClient((request) async {
        if (request.url == update.checksumDownloadUri) {
          return http.Response(
            checksumText,
            200,
            request: request,
          );
        }
        if (request.url == update.manifestDownloadUri) {
          return _manifestResponse(request, bytes, update.tagName);
        }
        if (request.url == update.signatureDownloadUri) {
          return _signatureResponse(request);
        }
        if (request.url == update.apkDownloadUri) {
          return http.Response.bytes(
            bytes,
            200,
            request: request,
            headers: {'content-length': bytes.length.toString()},
          );
        }
        fail('Unexpected update request: ${request.url}');
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );
      final progress = <int>[];

      final file = await updater.downloadVerifiedApk(
        update,
        onProgress: (received, total) {
          expect(total, bytes.length);
          progress.add(received);
        },
      );

      expect(await file.readAsBytes(), Uint8List.fromList(bytes));
      expect(progress, isNotEmpty);
      expect(progress.last, bytes.length);
      expect(file.path, endsWith('rhm-update-0.1.6.apk'));
      updater.close();
    });

    test('rejects a checksum mismatch and deletes the corrupt partial APK', () async {
      final bytes = _apkBytes();
      final checksumText = '${List.filled(64, '0').join()}  app-release.apk\n';
      final release = _releaseForApk(bytes, checksumText);
      final update = RhmUpdateService.parseRelease(
        release,
        currentVersion: '0.1.5',
      )!;
      final client = MockClient((request) async {
        if (request.url == update.checksumDownloadUri) {
          return http.Response(checksumText, 200, request: request);
        }
        return http.Response.bytes(bytes, 200, request: request);
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      await expectLater(
        updater.downloadVerifiedApk(update),
        throwsA(isA<RhmUpdateException>()),
      );
      expect(
        await File('${directory.path}/rhm-update-0.1.6.apk.part').exists(),
        isFalse,
      );
      updater.close();
    });

    test('resumes a partial APK using an HTTP Range request', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\n';
      final release = _releaseForApk(bytes, checksumText);
      final update = RhmUpdateService.parseRelease(
        release,
        currentVersion: '0.1.5',
      )!;
      final partial = File('${directory.path}/rhm-update-0.1.6.apk.part');
      await partial.writeAsBytes(bytes.sublist(0, 5));
      final client = MockClient((request) async {
        if (request.url == update.checksumDownloadUri) {
          return http.Response(checksumText, 200, request: request);
        }
        if (request.url == update.manifestDownloadUri) {
          return _manifestResponse(request, bytes, update.tagName);
        }
        if (request.url == update.signatureDownloadUri) {
          return _signatureResponse(request);
        }
        expect(request.headers['range'], 'bytes=5-');
        final remaining = bytes.sublist(5);
        return http.Response.bytes(
          remaining,
          206,
          request: request,
          headers: {
            'content-range': 'bytes 5-${bytes.length - 1}/${bytes.length}',
            'content-length': remaining.length.toString(),
          },
        );
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      final file = await updater.downloadVerifiedApk(update);

      expect(await file.readAsBytes(), Uint8List.fromList(bytes));
      updater.close();
    });

    test('rejects manifests for incompatible platform, ABI, channel and minimum version', () async {
      Future<void> expectManifestRejected({
        String platform = 'android',
        String abi = 'arm64-v8a',
        String channel = 'stable',
        String minimumAppVersion = '0.1.4',
        List<Object?> dependencies = const [],
      }) async {
        final bytes = _apkBytes();
        final checksumText = '${_checksum(bytes)}  app-release.apk\n';
        final update = RhmUpdateService.parseRelease(
          _releaseForApk(
            bytes,
            checksumText,
            platform: platform,
            abi: abi,
            channel: channel,
            minimumAppVersion: minimumAppVersion,
            dependencies: dependencies,
          ),
          currentVersion: '0.1.5',
        )!;
        final client = MockClient((request) async {
          if (request.url == update.checksumDownloadUri) {
            return http.Response(checksumText, 200, request: request);
          }
          if (request.url == update.manifestDownloadUri) {
            return _manifestResponse(
              request,
              bytes,
              update.tagName,
              platform: platform,
              abi: abi,
              channel: channel,
              minimumAppVersion: minimumAppVersion,
              dependencies: dependencies,
            );
          }
          if (request.url == update.signatureDownloadUri) {
            return _signatureResponse(request);
          }
          if (request.url == update.apkDownloadUri) {
            return http.Response.bytes(bytes, 200, request: request);
          }
          fail('Unexpected update request: ${request.url}');
        });
        final updater = RhmUpdateService(
          httpClient: client,
          downloadDirectory: directory,
        );
        await expectLater(
          updater.downloadVerifiedApk(update),
          throwsA(isA<RhmUpdateException>()),
        );
        expect(
          await File('${directory.path}/rhm-update-0.1.6.apk').exists(),
          isFalse,
        );
        updater.close();
      }

      await expectManifestRejected(platform: 'ios');
      await expectManifestRejected(abi: 'arm64-v8b');
      await expectManifestRejected(channel: 'beta');
      await expectManifestRejected(minimumAppVersion: '0.1.6');
      await expectManifestRejected(minimumAppVersion: '01.0.4');
      await expectManifestRejected(dependencies: ['unknown-runtime-package']);
    });

    test('rejects a signed manifest when its digest differs from the downloaded APK', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\n';
      final release = _releaseForApk(bytes, checksumText);
      final update = RhmUpdateService.parseRelease(
        release,
        currentVersion: '0.1.5',
      )!;
      final client = MockClient((request) async {
        if (request.url == update.checksumDownloadUri) {
          return http.Response(checksumText, 200, request: request);
        }
        if (request.url == update.manifestDownloadUri) {
          return _manifestResponse(
            request,
            bytes,
            update.tagName,
            digestOverride: List<String>.filled(64, '0').join(),
          );
        }
        if (request.url == update.signatureDownloadUri) {
          return _signatureResponse(request);
        }
        if (request.url == update.apkDownloadUri) {
          return http.Response.bytes(bytes, 200, request: request);
        }
        fail('Unexpected update request: ${request.url}');
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      await expectLater(
        updater.downloadVerifiedApk(update),
        throwsA(isA<RhmUpdateException>()),
      );
      expect(
        await File('${directory.path}/rhm-update-0.1.6.apk').exists(),
        isFalse,
      );
      updater.close();
    });

    test('rejects a manifest whose detached signature is invalid', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\n';
      final update = RhmUpdateService.parseRelease(
        _releaseForApk(bytes, checksumText),
        currentVersion: '0.1.5',
      )!;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(signerChannel, (call) async {
        expect(call.method, 'verifyReleaseManifest');
        return false;
      });
      final client = MockClient((request) async {
        if (request.url == update.checksumDownloadUri) {
          return http.Response(checksumText, 200, request: request);
        }
        if (request.url == update.manifestDownloadUri) {
          return _manifestResponse(request, bytes, update.tagName);
        }
        if (request.url == update.signatureDownloadUri) {
          return _signatureResponse(request);
        }
        if (request.url == update.apkDownloadUri) {
          return http.Response.bytes(bytes, 200, request: request);
        }
        fail('Unexpected update request: ${request.url}');
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      await expectLater(
        updater.downloadVerifiedApk(update),
        throwsA(isA<RhmUpdateException>()),
      );
      expect(
        await File('${directory.path}/rhm-update-0.1.6.apk').exists(),
        isFalse,
      );
      updater.close();
    });

    test('restarts from zero when the server ignores a Range request', () async {
      final bytes = _apkBytes();
      final checksumText = '${_checksum(bytes)}  app-release.apk\n';
      final update = RhmUpdateService.parseRelease(
        _releaseForApk(bytes, checksumText),
        currentVersion: '0.1.5',
      )!;
      final partial = File('${directory.path}/rhm-update-0.1.6.apk.part');
      await partial.writeAsBytes([1, 2, 3]);
      final client = MockClient((request) async {
        if (request.url == update.checksumDownloadUri) {
          return http.Response(checksumText, 200, request: request);
        }
        if (request.url == update.manifestDownloadUri) {
          return _manifestResponse(request, bytes, update.tagName);
        }
        if (request.url == update.signatureDownloadUri) {
          return _signatureResponse(request);
        }
        expect(request.headers['range'], 'bytes=3-');
        return http.Response.bytes(bytes, 200, request: request);
      });
      final updater = RhmUpdateService(
        httpClient: client,
        downloadDirectory: directory,
      );

      final file = await updater.downloadVerifiedApk(update);

      expect(await file.readAsBytes(), Uint8List.fromList(bytes));
      updater.close();
    });
  });
}
