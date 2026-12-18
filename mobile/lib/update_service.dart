import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class RhmUpdate {
  const RhmUpdate({
    required this.version,
    required this.installedVersion,
    required this.tagName,
    required this.apkDownloadUri,
    required this.checksumDownloadUri,
    required this.manifestDownloadUri,
    required this.signatureDownloadUri,
    required this.apkSize,
    required this.checksumSize,
    required this.manifestSize,
    required this.signatureSize,
    required this.releaseNotes,
    required this.releaseUrl,
    required this.publishedAt,
  });

  final String version;
  final String installedVersion;
  final String tagName;
  final Uri apkDownloadUri;
  final Uri checksumDownloadUri;
  final Uri manifestDownloadUri;
  final Uri signatureDownloadUri;
  final int apkSize;
  final int checksumSize;
  final int manifestSize;
  final int signatureSize;
  final String releaseNotes;
  final String releaseUrl;
  final DateTime? publishedAt;
}

class RhmUpdateException implements Exception {
  const RhmUpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

class RhmUpdateCancelledException implements Exception {
  const RhmUpdateCancelledException();

  @override
  String toString() => 'تم إلغاء تنزيل التحديث.';
}

typedef RhmUpdateProgressCallback = void Function(
  int receivedBytes,
  int totalBytes,
);

class RhmUpdateService {
  static const int maxApkBytes = 100 * 1024 * 1024;
  static const int maxChecksumBytes = 1024;
  static const int maxManifestBytes = 16 * 1024;
  static const int maxManifestSignatureBytes = 8 * 1024;
  static const MethodChannel _signerChannel =
      MethodChannel('com.rhm.rhm_mobile/embedded_python');
  static const String repositoryOwner = 'HamoideAbd123';
  static const String repositoryName = 'RHM-Mobile-Server';
  static final Uri latestReleaseApiUri = Uri.https(
    'api.github.com',
    '/repos/$repositoryOwner/$repositoryName/releases/latest',
  );

  RhmUpdateService({
    http.Client? httpClient,
    this._downloadDirectory,
  }) : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Directory? _downloadDirectory;
  StreamSubscription<List<int>>? _activeDownloadSubscription;
  Completer<void>? _activeDownloadCompleter;
  Completer<void>? _activeDownloadCancellation;
  bool _cancelRequested = false;
  bool _closed = false;

  static bool isNewerVersion(String latest, String current) {
    List<int>? parts(String value) {
      final normalized = value.replaceFirst(RegExp(r'^[vV]'), '');
      if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(normalized)) {
        return null;
      }
      return normalized.split('.').map(int.parse).toList();
    }

    final left = parts(latest);
    final right = parts(current);
    if (left == null || right == null) return false;
    for (var i = 0; i < 3; i++) {
      if (left[i] != right[i]) return left[i] > right[i];
    }
    return false;
  }

  static bool _isTrustedReleasePage(Uri uri, String tag) {
    return uri.scheme == 'https' &&
        uri.host == 'github.com' &&
        uri.userInfo.isEmpty &&
        uri.port == 443 &&
        uri.pathSegments.length == 5 &&
        uri.pathSegments[0] == repositoryOwner &&
        uri.pathSegments[1] == repositoryName &&
        uri.pathSegments[2] == 'releases' &&
        uri.pathSegments[3] == 'tag' &&
        uri.pathSegments[4] == tag &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }

  static bool _isTrustedAssetUri(Uri uri, String tag, String fileName) {
    return uri.scheme == 'https' &&
        uri.host == 'github.com' &&
        uri.userInfo.isEmpty &&
        uri.port == 443 &&
        uri.pathSegments.length == 6 &&
        uri.pathSegments[0] == repositoryOwner &&
        uri.pathSegments[1] == repositoryName &&
        uri.pathSegments[2] == 'releases' &&
        uri.pathSegments[3] == 'download' &&
        uri.pathSegments[4] == tag &&
        uri.pathSegments[5] == fileName &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }

  static bool _isTrustedAssetResponse(Uri uri) {
    const allowedHosts = {
      'github.com',
      'release-assets.githubusercontent.com',
      'objects.githubusercontent.com',
      'github-releases.githubusercontent.com',
    };
    return uri.scheme == 'https' &&
        uri.port == 443 &&
        allowedHosts.contains(uri.host) &&
        uri.userInfo.isEmpty;
  }

  static RhmUpdate? parseRelease(
    Object? value, {
    required String currentVersion,
  }) {
    if (value is! Map<String, dynamic> ||
        value['draft'] == true ||
        value['prerelease'] == true ||
        value['tag_name'] is! String ||
        value['assets'] is! List) {
      throw const FormatException('بيانات إصدار RHM غير صالحة.');
    }

    final tag = value['tag_name'] as String;
    if (!RegExp(r'^v?\d+\.\d+\.\d+$').hasMatch(tag)) {
      throw const FormatException('صيغة رقم إصدار RHM غير صالحة.');
    }
    final version = tag.replaceFirst(RegExp(r'^[vV]'), '');
    if (!isNewerVersion(version, currentVersion)) return null;

    final rawReleaseUrl = value['html_url'];
    final releaseUri = rawReleaseUrl is String
        ? Uri.tryParse(rawReleaseUrl)
        : null;
    if (releaseUri == null || !_isTrustedReleasePage(releaseUri, tag)) {
      throw const FormatException('مصدر إصدار RHM غير موثوق.');
    }

    Map<String, dynamic>? findAsset(String name) {
      final matches = (value['assets'] as List)
          .whereType<Map>()
          .where((asset) => asset['name'] == name)
          .toList();
      if (matches.length != 1) return null;
      return Map<String, dynamic>.from(matches.single);
    }

    final apk = findAsset('app-release.apk');
    final checksum = findAsset('app-release.apk.sha256');
    final manifest = findAsset('app-release.manifest.json');
    final signature = findAsset('app-release.manifest.json.sig');
    final apkSize = apk?['size'];
    final checksumSize = checksum?['size'];
    final manifestSize = manifest?['size'];
    final signatureSize = signature?['size'];
    final apkUriValue = apk?['browser_download_url'];
    final checksumUriValue = checksum?['browser_download_url'];
    final manifestUriValue = manifest?['browser_download_url'];
    final signatureUriValue = signature?['browser_download_url'];
    final apkUri = apkUriValue is String ? Uri.tryParse(apkUriValue) : null;
    final checksumUri = checksumUriValue is String
        ? Uri.tryParse(checksumUriValue)
        : null;
    final manifestUri = manifestUriValue is String
        ? Uri.tryParse(manifestUriValue)
        : null;
    final signatureUri = signatureUriValue is String
        ? Uri.tryParse(signatureUriValue)
        : null;

    if (apk == null ||
        checksum == null ||
        manifest == null ||
        signature == null ||
        apkSize is! int ||
        apkSize <= 0 ||
        apkSize > maxApkBytes ||
        checksumSize is! int ||
        checksumSize <= 0 ||
        checksumSize > maxChecksumBytes ||
        manifestSize is! int ||
        manifestSize <= 0 ||
        manifestSize > maxManifestBytes ||
        signatureSize is! int ||
        signatureSize <= 0 ||
        signatureSize > maxManifestSignatureBytes ||
        apkUri == null ||
        checksumUri == null ||
        manifestUri == null ||
        signatureUri == null ||
        !_isTrustedAssetUri(apkUri, tag, 'app-release.apk') ||
        !_isTrustedAssetUri(checksumUri, tag, 'app-release.apk.sha256') ||
        !_isTrustedAssetUri(manifestUri, tag, 'app-release.manifest.json') ||
        !_isTrustedAssetUri(signatureUri, tag, 'app-release.manifest.json.sig')) {
      throw const FormatException('الإصدار لا يحتوي على ملفات تحديث صالحة وآمنة.');
    }

    final rawPublishedAt = value['published_at'];
    final rawNotes = value['body'];
    final releaseNotes = rawNotes is String
        ? rawNotes.substring(0, rawNotes.length > 20000 ? 20000 : rawNotes.length)
        : '';

    return RhmUpdate(
      version: version,
      installedVersion: currentVersion,
      tagName: tag,
      apkDownloadUri: apkUri,
      checksumDownloadUri: checksumUri,
      manifestDownloadUri: manifestUri,
      signatureDownloadUri: signatureUri,
      apkSize: apkSize,
      checksumSize: checksumSize,
      manifestSize: manifestSize,
      signatureSize: signatureSize,
      releaseNotes: releaseNotes,
      releaseUrl: releaseUri.toString(),
      publishedAt: rawPublishedAt is String
          ? DateTime.tryParse(rawPublishedAt)?.toUtc()
          : null,
    );
  }

  Future<RhmUpdate?> checkForUpdate({String? currentVersion}) async {
    if (_closed) throw const RhmUpdateException('خدمة التحديث مغلقة.');
    final installedVersion = currentVersion ??
        (await PackageInfo.fromPlatform()).version;
    final request = http.Request('GET', latestReleaseApiUri)
      ..followRedirects = false
      ..maxRedirects = 0
      ..headers['accept'] = 'application/vnd.github+json'
      ..headers['x-github-api-version'] = '2022-11-28'
      ..headers['user-agent'] = 'RHM-Android-Updater';
    final response = await _send(
      request,
      timeout: const Duration(seconds: 20),
      maxBodyBytes: 256 * 1024,
    );
    if (response.statusCode != 200) {
      if (response.statusCode == 404) {
        throw const RhmUpdateException('لا يوجد إصدار مستقر منشور لتطبيق RHM حتى الآن.');
      }
      if (response.statusCode == 403 || response.statusCode == 429) {
        throw const RhmUpdateException('وصل فحص GitHub إلى حد الطلبات المؤقت. سيُعاد الفحص لاحقًا.');
      }
      throw RhmUpdateException('تعذر جلب إصدار RHM من GitHub (HTTP ${response.statusCode}).');
    }

    final finalUri = response.request?.url ?? latestReleaseApiUri;
    if (finalUri != latestReleaseApiUri) {
      throw const RhmUpdateException('تم رفض تحويل غير متوقع أثناء فحص التحديث.');
    }

    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const RhmUpdateException('استجابة GitHub الخاصة بالتحديث غير صالحة.');
    }
    try {
      return parseRelease(decoded, currentVersion: installedVersion);
    } on FormatException catch (error) {
      throw RhmUpdateException(error.message);
    }
  }

  Future<T> _awaitWithCancellation<T>(
    Future<T> operation,
    Future<void>? cancellation,
  ) {
    if (cancellation == null) return operation;
    return Future.any<T>([
      operation,
      cancellation.then<T>((_) {
        throw const RhmUpdateCancelledException();
      }),
    ]);
  }

  Future<http.Response> _send(
    http.Request request, {
    required Duration timeout,
    int? maxBodyBytes,
    Future<void>? cancellation,
  }) async {
    try {
      http.BaseRequest outgoingRequest = request;
      if (cancellation != null) {
        outgoingRequest = http.AbortableRequest(
          request.method,
          request.url,
          abortTrigger: cancellation,
        )
          ..followRedirects = request.followRedirects
          ..maxRedirects = request.maxRedirects
          ..persistentConnection = request.persistentConnection
          ..headers.addAll(request.headers)
          ..bodyBytes = request.bodyBytes;
      }

      final streamed = await _awaitWithCancellation(
        _http.send(outgoingRequest).timeout(timeout),
        cancellation,
      );
      final builder = BytesBuilder(copy: false);
      var received = 0;
      await _awaitWithCancellation(() async {
        await for (final chunk in streamed.stream.timeout(timeout)) {
          received += chunk.length;
          if (maxBodyBytes != null && received > maxBodyBytes) {
            throw const RhmUpdateException('تجاوز ملف بيانات التحديث الحجم المسموح.');
          }
          builder.add(chunk);
        }
      }(), cancellation);
      return http.Response.bytes(
        builder.takeBytes(),
        streamed.statusCode,
        request: streamed.request,
        headers: streamed.headers,
        isRedirect: streamed.isRedirect,
        persistentConnection: streamed.persistentConnection,
        reasonPhrase: streamed.reasonPhrase,
      );
    } on RhmUpdateCancelledException {
      rethrow;
    } on http.RequestAbortedException {
      throw const RhmUpdateCancelledException();
    } on TimeoutException {
      throw const RhmUpdateException('انتهت مهلة الاتصال بخدمة تحديث RHM.');
    } on RhmUpdateException {
      rethrow;
    } on http.ClientException {
      throw const RhmUpdateException('تعذر الاتصال بـ GitHub. تحقق من الإنترنت ثم أعد المحاولة.');
    } on SocketException {
      throw const RhmUpdateException('لا يوجد اتصال إنترنت متاح لفحص تحديث RHM.');
    }
  }

  Future<String> _fetchExpectedChecksum(
    RhmUpdate update, {
    Future<void>? cancellation,
  }) async {
    final request = http.Request('GET', update.checksumDownloadUri)
      ..followRedirects = true
      ..maxRedirects = 5
      ..headers['accept'] = 'text/plain'
      ..headers['user-agent'] = 'RHM-Android-Updater';
    final response = await _send(
      request,
      timeout: const Duration(seconds: 30),
      maxBodyBytes: maxChecksumBytes,
      cancellation: cancellation,
    );
    final finalUri = response.request?.url ?? update.checksumDownloadUri;
    if (!_isTrustedAssetResponse(finalUri) ||
        response.statusCode != 200 ||
        response.bodyBytes.isEmpty ||
        response.bodyBytes.length > maxChecksumBytes ||
        response.bodyBytes.length != update.checksumSize) {
      throw const RhmUpdateException('تعذر تحميل ملف التحقق SHA-256 أو أن حجمه غير صحيح.');
    }

    final text = utf8.decode(response.bodyBytes, allowMalformed: false).trim();
    final lines = text.split(RegExp(r'[\r\n]+'));
    if (lines.length != 1) {
      throw const FormatException('ملف SHA-256 المنشور غير صالح.');
    }
    final fields = lines.single.trim().split(RegExp(r'\s+'));
    if (fields.isEmpty ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(fields.first) ||
        fields.length > 2 ||
        (fields.length == 2 &&
            fields[1] != 'app-release.apk' &&
            fields[1] != '*app-release.apk')) {
      throw const FormatException('ملف SHA-256 المنشور غير صالح.');
    }
    return fields.first.toLowerCase();
  }

  Future<File> downloadVerifiedApk(
    RhmUpdate update, {
    RhmUpdateProgressCallback? onProgress,
  }) async {
    if (_closed) throw const RhmUpdateException('خدمة التحديث مغلقة.');
    _cancelRequested = false;
    final cancellation = Completer<void>();
    _activeDownloadCancellation = cancellation;
    try {
      final expectedDigest = await _fetchExpectedChecksum(
        update,
        cancellation: cancellation.future,
      );
      if (_cancelRequested) throw const RhmUpdateCancelledException();
    final directory = _downloadDirectory ?? await getTemporaryDirectory();
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    final apk = File('${directory.path}/rhm-update-${update.version}.apk');
    final partial = File('${apk.path}.part');
    var offset = await partial.exists() ? await partial.length() : 0;
    if (offset > update.apkSize) {
      await partial.delete();
      offset = 0;
    }

    if (offset < update.apkSize) {
      final request = http.Request('GET', update.apkDownloadUri)
        ..followRedirects = true
        ..maxRedirects = 5
        ..headers['accept'] = 'application/vnd.android.package-archive'
        ..headers['user-agent'] = 'RHM-Android-Updater';
      if (offset > 0) {
        request.headers['range'] = 'bytes=$offset-';
      }

      http.StreamedResponse response;
      try {
        final abortableRequest = http.AbortableRequest(
          request.method,
          request.url,
          abortTrigger: cancellation.future,
        )
          ..followRedirects = request.followRedirects
          ..maxRedirects = request.maxRedirects
          ..persistentConnection = request.persistentConnection
          ..headers.addAll(request.headers)
          ..bodyBytes = request.bodyBytes;
        response = await _awaitWithCancellation(
          _http.send(abortableRequest).timeout(const Duration(minutes: 5)),
          cancellation.future,
        );
      } on RhmUpdateCancelledException {
        rethrow;
      } on http.RequestAbortedException {
        throw const RhmUpdateCancelledException();
      } on TimeoutException {
        throw const RhmUpdateException('انتهت مهلة تنزيل تحديث RHM. يمكنك إعادة المحاولة واستكمال التنزيل.');
      } on http.ClientException {
        throw const RhmUpdateException('انقطع الاتصال أثناء تنزيل تحديث RHM. يمكنك إعادة المحاولة.');
      } on SocketException {
        throw const RhmUpdateException('انقطع اتصال الإنترنت أثناء تنزيل تحديث RHM.');
      }

      final finalUri = response.request?.url ?? update.apkDownloadUri;
      if (!_isTrustedAssetResponse(finalUri)) {
        await response.stream.drain<void>();
        throw const RhmUpdateException('تم رفض وجهة تنزيل APK غير موثوقة.');
      }

      if (_cancelRequested) {
        await response.stream.drain<void>();
        throw const RhmUpdateCancelledException();
      }
      var append = false;
      if (response.statusCode == 206) {
        final contentRange = response.headers['content-range'];
        final match = contentRange == null
            ? null
            : RegExp(r'^bytes (\d+)-(\d+)/(\d+)$').firstMatch(contentRange);
        if (match == null ||
            int.parse(match.group(1)!) != offset ||
            int.parse(match.group(3)!) != update.apkSize) {
          await response.stream.drain<void>();
          throw const RhmUpdateException('استجابة استكمال التنزيل غير متوافقة مع حجم الإصدار.');
        }
        append = offset > 0;
      } else if (response.statusCode == 200) {
        offset = 0;
      } else {
        await response.stream.drain<void>();
        throw RhmUpdateException('فشل تنزيل APK (HTTP ${response.statusCode}).');
      }

      final expectedRemaining = update.apkSize - offset;
      if (response.contentLength != null &&
          response.contentLength! >= 0 &&
          response.contentLength != expectedRemaining) {
        await response.stream.drain<void>();
        throw const RhmUpdateException('حجم استجابة APK لا يطابق بيانات الإصدار.');
      }

      await _streamApkToFile(
        response,
        partial,
        append: append,
        initialBytes: offset,
        totalBytes: update.apkSize,
        onProgress: onProgress,
      );
    }

    final actualSize = await partial.length();
    if (actualSize != update.apkSize) {
      throw const RhmUpdateException('اكتمل الاتصال لكن حجم APK غير مكتمل. أعد المحاولة لاستكمال التنزيل.');
    }

    final header = await partial.openRead(0, 4).first;
    if (header.length < 4 ||
        header[0] != 0x50 ||
        header[1] != 0x4b ||
        header[2] != 0x03 ||
        header[3] != 0x04) {
      await partial.delete();
      throw const RhmUpdateException('الملف الذي تم تنزيله ليس حزمة APK صالحة.');
    }

    final actualDigest = (await sha256.bind(partial.openRead()).first).toString();
    if (actualDigest != expectedDigest) {
      await partial.delete();
      throw const RhmUpdateException('فشل التحقق من سلامة ملف APK (SHA-256). حُذف الملف غير المطابق.');
    }

    if (await apk.exists()) await apk.delete();
    final verifiedApk = await partial.rename(apk.path);
    try {
      await _verifySignedReleaseManifest(
        update,
        apk: verifiedApk,
        expectedDigest: expectedDigest,
        cancellation: cancellation.future,
      );
      if (_cancelRequested) {
        throw const RhmUpdateCancelledException();
      }
      return verifiedApk;
    } catch (_) {
      if (await verifiedApk.exists()) await verifiedApk.delete();
      rethrow;
    }
    } finally {
      if (identical(_activeDownloadCancellation, cancellation)) {
        _activeDownloadCancellation = null;
      }
    }
  }

  Future<void> _streamApkToFile(
    http.StreamedResponse response,
    File partial, {
    required bool append,
    required int initialBytes,
    required int totalBytes,
    RhmUpdateProgressCallback? onProgress,
  }) async {
    if (_cancelRequested) throw const RhmUpdateCancelledException();
    final sink = partial.openWrite(mode: append ? FileMode.append : FileMode.write);
    final completer = Completer<void>();
    StreamSubscription<List<int>>? subscription;
    var received = initialBytes;
    _activeDownloadCompleter = completer;

    subscription = response.stream.listen(
      (chunk) {
        if (_cancelRequested) {
          unawaited(subscription?.cancel());
          if (!completer.isCompleted) {
            completer.completeError(const RhmUpdateCancelledException());
          }
          return;
        }
        if (received + chunk.length > totalBytes) {
          unawaited(subscription?.cancel());
          if (!completer.isCompleted) {
            completer.completeError(
              const RhmUpdateException('تجاوز تنزيل APK الحجم المعلن.'),
            );
          }
          return;
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, totalBytes);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!completer.isCompleted) completer.completeError(error, stackTrace);
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete();
      },
      cancelOnError: true,
    );
    _activeDownloadSubscription = subscription;

    try {
      await completer.future;
      await sink.flush();
    } finally {
      await subscription.cancel();
      await sink.close();
      _activeDownloadSubscription = null;
      _activeDownloadCompleter = null;
    }
  }

  Future<void> cancelDownload() async {
    _cancelRequested = true;
    final cancellation = _activeDownloadCancellation;
    if (cancellation != null && !cancellation.isCompleted) {
      cancellation.complete();
    }
    final subscription = _activeDownloadSubscription;
    final completer = _activeDownloadCompleter;
    if (completer != null && !completer.isCompleted) {
      // Complete the awaited download future before cancel triggers onDone;
      // otherwise a cancelled stream could be mistaken for a successful EOF.
      completer.completeError(const RhmUpdateCancelledException());
    }
    if (subscription != null) await subscription.cancel();
  }

  Future<void> _verifySignedReleaseManifest(
    RhmUpdate update, {
    required File apk,
    required String expectedDigest,
    Future<void>? cancellation,
  }) async {
    final manifestRequest = http.Request('GET', update.manifestDownloadUri)
      ..followRedirects = true
      ..maxRedirects = 5
      ..headers['accept'] = 'application/json'
      ..headers['user-agent'] = 'RHM-Android-Updater';
    final signatureRequest = http.Request('GET', update.signatureDownloadUri)
      ..followRedirects = true
      ..maxRedirects = 5
      ..headers['accept'] = 'text/plain'
      ..headers['user-agent'] = 'RHM-Android-Updater';

    final manifestResponse = await _send(
      manifestRequest,
      timeout: const Duration(seconds: 30),
      maxBodyBytes: maxManifestBytes,
      cancellation: cancellation,
    );
    final signatureResponse = await _send(
      signatureRequest,
      timeout: const Duration(seconds: 30),
      maxBodyBytes: maxManifestSignatureBytes,
      cancellation: cancellation,
    );
    final manifestFinalUri =
        manifestResponse.request?.url ?? update.manifestDownloadUri;
    final signatureFinalUri =
        signatureResponse.request?.url ?? update.signatureDownloadUri;
    if (!_isTrustedAssetResponse(manifestFinalUri) ||
        !_isTrustedAssetResponse(signatureFinalUri) ||
        manifestResponse.statusCode != 200 ||
        signatureResponse.statusCode != 200 ||
        manifestResponse.bodyBytes.length != update.manifestSize ||
        signatureResponse.bodyBytes.length != update.signatureSize) {
      throw const RhmUpdateException('تعذر تحميل بيان الإصدار الموقع أو أن حجمه غير صحيح.');
    }

    Map<String, dynamic> root;
    try {
      final decoded = jsonDecode(
        utf8.decode(manifestResponse.bodyBytes, allowMalformed: false),
      );
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Manifest root must be an object');
      }
      root = decoded;
    } on FormatException {
      throw const RhmUpdateException('بيان الإصدار الموقع غير صالح.');
    }

    const requiredRootKeys = {
      'abi',
      'apk',
      'channel',
      'dependencies',
      'minimum_app_version',
      'package_name',
      'platform',
      'schema_version',
      'tag_name',
      'version',
    };
    if (root.keys.toSet().difference(requiredRootKeys).isNotEmpty ||
        requiredRootKeys.difference(root.keys.toSet()).isNotEmpty) {
      throw const RhmUpdateException('بنية بيان الإصدار غير مدعومة.');
    }
    final apkRecord = root['apk'];
    if (apkRecord is! Map<String, dynamic>) {
      throw const RhmUpdateException('بيانات APK داخل البيان غير صالحة.');
    }
    const requiredApkKeys = {'name', 'sha256', 'size'};
    if (apkRecord.keys.toSet().difference(requiredApkKeys).isNotEmpty ||
        requiredApkKeys.difference(apkRecord.keys.toSet()).isNotEmpty) {
      throw const RhmUpdateException('حقول APK داخل البيان غير مدعومة.');
    }

    final manifestSize = apkRecord['size'];
    final manifestDigest = apkRecord['sha256'];
    final minimumAppVersion = root['minimum_app_version'];
    final dependencies = root['dependencies'];
    final canonicalVersionPattern = RegExp(
      r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*),
    );
    if (root['schema_version'] != 1 ||
        root['platform'] != 'android' ||
        root['abi'] != 'arm64-v8a' ||
        root['channel'] != 'stable' ||
        dependencies is! List ||
        dependencies.isNotEmpty ||
        minimumAppVersion is! String ||
        !canonicalVersionPattern.hasMatch(minimumAppVersion) ||
        RhmUpdateService.isNewerVersion(
          minimumAppVersion,
          update.installedVersion,
        ) ||
        RhmUpdateService.isNewerVersion(
          minimumAppVersion,
          update.version,
        ) ||
        root['tag_name'] != update.tagName ||
        root['version'] != update.version ||
        root['package_name'] != 'com.rhm.rhm_mobile' ||
        apkRecord['name'] != 'app-release.apk' ||
        manifestSize is! int ||
        manifestSize != update.apkSize ||
        await apk.length() != update.apkSize ||
        manifestDigest is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(manifestDigest) ||
        manifestDigest != expectedDigest) {
      throw const RhmUpdateException(
        'بيان الإصدار لا يطابق المنصة أو ABI أو القناة أو الحد الأدنى للإصدار أو بصمة APK.',
      );
    }

    final signatureText = utf8.decode(
      signatureResponse.bodyBytes,
      allowMalformed: false,
    ).trim();
    List<int> signatureBytes;
    try {
      signatureBytes = base64Decode(signatureText);
    } on FormatException {
      throw const RhmUpdateException('توقيع بيان الإصدار ليس Base64 صالحًا.');
    }
    if (signatureBytes.isEmpty || signatureBytes.length > 4096) {
      throw const RhmUpdateException('حجم توقيع بيان الإصدار غير صالح.');
    }

    bool verified;
    try {
      verified = await _signerChannel.invokeMethod<bool>(
            'verifyReleaseManifest',
            {
              'apkPath': apk.path,
              'manifestBase64': base64Encode(manifestResponse.bodyBytes),
              'signatureBase64': signatureText,
            },
          ) ??
          false;
    } on PlatformException {
      throw const RhmUpdateException(
        'تعذر التحقق من توقيع بيان الإصدار باستخدام شهادة APK.',
      );
    }
    if (!verified) {
      throw const RhmUpdateException(
        'تم رفض التحديث: توقيع بيان الإصدار لا يطابق شهادة APK.',
      );
    }
  }

  Future<void> verifyInstalledSigningIdentity(String apkPath) async {
    if (apkPath.isEmpty || apkPath.length > 4096) {
      throw const RhmUpdateException('مسار APK غير صالح للتحقق من هوية التوقيع.');
    }
    bool matches;
    try {
      matches = await _signerChannel.invokeMethod<bool>(
            'verifyUpdateSigner',
            {'apkPath': apkPath},
          ) ??
          false;
    } on PlatformException {
      throw const RhmUpdateException(
        'تعذر التحقق من شهادة APK المثبت. لم يتم فتح مثبت Android.',
      );
    }
    if (!matches) {
      throw const RhmUpdateException(
        'تم رفض التحديث: معرّف التطبيق أو شهادة توقيعه لا تتوافق مع النسخة المثبتة.',
      );
    }
  }

  Future<void> downloadAndInstall(
    RhmUpdate update, {
    RhmUpdateProgressCallback? onProgress,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('تحديث APK متاح على Android فقط.');
    }
    final apk = await downloadVerifiedApk(update, onProgress: onProgress);
    try {
      await verifyInstalledSigningIdentity(apk.path);
      if (_cancelRequested) {
        throw const RhmUpdateCancelledException();
      }
    } catch (_) {
      if (await apk.exists()) await apk.delete();
      rethrow;
    }
    final result = await OpenFilex.open(apk.path);
    if (result.type != ResultType.done) {
      throw RhmUpdateException(
        'تعذر فتح مثبت Android: ${result.message}. بقي الملف المحقق في مساحة التطبيق.',
      );
    }
  }

  void close() {
    _closed = true;
    _http.close();
  }
}

class RhmAppUpdateNotifications {
  RhmAppUpdateNotifications._();

  static final RhmAppUpdateNotifications instance =
      RhmAppUpdateNotifications._();

  static const _notifiedVersionKey = 'rhm.app_update.notified_version';
  static const _channelId = 'rhm_app_updates';
  static const _notificationId = 0x52484d;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );
  bool _initialized = false;

  Future<void> initialize({bool requestPermission = false}) async {
    if (!_initialized) {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      );
      await _plugin.initialize(settings);
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          'RHM App Updates',
          description: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
        ),
      );
      _initialized = true;
    }
    if (requestPermission) {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
    }
  }

  Future<void> showTestNotification() async {
    await initialize(requestPermission: true);
    await _plugin.show(
      _notificationId + 1,
      'اختبار إشعارات تحديث RHM',
      'إشعارات التحديث تعمل على هذا الهاتف.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'RHM App Updates',
          channelDescription: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  Future<bool> notifyIfNew(RhmUpdate update) async {
    final lastNotified = await _storage.read(key: _notifiedVersionKey);
    if (lastNotified == update.version) return false;
    await initialize();
    await _plugin.show(
      _notificationId,
      'يتوفر تحديث جديد لتطبيق RHM',
      'الإصدار ${update.version} متاح. افتح RHM لمراجعة سجل التغييرات والتثبيت.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'RHM App Updates',
          channelDescription: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.status,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      payload: update.releaseUrl,
    );
    await _storage.write(key: _notifiedVersionKey, value: update.version);
    return true;
  }
}


class RhmAppUpdatePreferences {
  RhmAppUpdatePreferences._();

  static final RhmAppUpdatePreferences instance = RhmAppUpdatePreferences._();
  static const _automaticChecksKey = 'rhm.app_update.automatic_checks_enabled';

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );

  Future<bool> isAutomaticCheckEnabled() async {
    try {
      final value = await _storage.read(key: _automaticChecksKey);
      // Preserve the current updater behavior for existing installations.
      return value == null || value == 'true';
    } catch (_) {
      return true;
    }
  }

  Future<void> setAutomaticCheckEnabled(bool enabled) async {
    await _storage.write(
      key: _automaticChecksKey,
      value: enabled ? 'true' : 'false',
    );
  }
}
;
    if (root['schema_version'] != 1 ||
        root['platform'] != 'android' ||
        root['abi'] != 'arm64-v8a' ||
        root['channel'] != 'stable' ||
        dependencies is! List ||
        dependencies.isNotEmpty ||
        minimumAppVersion is! String ||
        !RegExp(canonicalVersionPattern).hasMatch(minimumAppVersion) ||
        RhmUpdateService.isNewerVersion(
          minimumAppVersion,
          update.installedVersion,
        ) ||
        RhmUpdateService.isNewerVersion(
          minimumAppVersion,
          update.version,
        ) ||
        root['tag_name'] != update.tagName ||
        root['version'] != update.version ||
        root['package_name'] != 'com.rhm.rhm_mobile' ||
        apkRecord['name'] != 'app-release.apk' ||
        manifestSize is! int ||
        manifestSize != update.apkSize ||
        await apk.length() != update.apkSize ||
        manifestDigest is! String ||
        !RegExp(r'^[a-f0-9]{64}
      throw const RhmUpdateException(
        'بيان الإصدار لا يطابق النسخة أو الحزمة أو بصمة APK المعلن عنها.',
      );
    }

    final signatureText = utf8.decode(
      signatureResponse.bodyBytes,
      allowMalformed: false,
    ).trim();
    List<int> signatureBytes;
    try {
      signatureBytes = base64Decode(signatureText);
    } on FormatException {
      throw const RhmUpdateException('توقيع بيان الإصدار ليس Base64 صالحًا.');
    }
    if (signatureBytes.isEmpty || signatureBytes.length > 4096) {
      throw const RhmUpdateException('حجم توقيع بيان الإصدار غير صالح.');
    }

    bool verified;
    try {
      verified = await _signerChannel.invokeMethod<bool>(
            'verifyReleaseManifest',
            {
              'apkPath': apk.path,
              'manifestBase64': base64Encode(manifestResponse.bodyBytes),
              'signatureBase64': signatureText,
            },
          ) ??
          false;
    } on PlatformException {
      throw const RhmUpdateException(
        'تعذر التحقق من توقيع بيان الإصدار باستخدام شهادة APK.',
      );
    }
    if (!verified) {
      throw const RhmUpdateException(
        'تم رفض التحديث: توقيع بيان الإصدار لا يطابق شهادة APK.',
      );
    }
  }

  Future<void> verifyInstalledSigningIdentity(String apkPath) async {
    if (apkPath.isEmpty || apkPath.length > 4096) {
      throw const RhmUpdateException('مسار APK غير صالح للتحقق من هوية التوقيع.');
    }
    bool matches;
    try {
      matches = await _signerChannel.invokeMethod<bool>(
            'verifyUpdateSigner',
            {'apkPath': apkPath},
          ) ??
          false;
    } on PlatformException {
      throw const RhmUpdateException(
        'تعذر التحقق من شهادة APK المثبت. لم يتم فتح مثبت Android.',
      );
    }
    if (!matches) {
      throw const RhmUpdateException(
        'تم رفض التحديث: معرّف التطبيق أو شهادة توقيعه لا تتوافق مع النسخة المثبتة.',
      );
    }
  }

  Future<void> downloadAndInstall(
    RhmUpdate update, {
    RhmUpdateProgressCallback? onProgress,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('تحديث APK متاح على Android فقط.');
    }
    final apk = await downloadVerifiedApk(update, onProgress: onProgress);
    try {
      await verifyInstalledSigningIdentity(apk.path);
      if (_cancelRequested) {
        throw const RhmUpdateCancelledException();
      }
    } catch (_) {
      if (await apk.exists()) await apk.delete();
      rethrow;
    }
    final result = await OpenFilex.open(apk.path);
    if (result.type != ResultType.done) {
      throw RhmUpdateException(
        'تعذر فتح مثبت Android: ${result.message}. بقي الملف المحقق في مساحة التطبيق.',
      );
    }
  }

  void close() {
    _closed = true;
    _http.close();
  }
}

class RhmAppUpdateNotifications {
  RhmAppUpdateNotifications._();

  static final RhmAppUpdateNotifications instance =
      RhmAppUpdateNotifications._();

  static const _notifiedVersionKey = 'rhm.app_update.notified_version';
  static const _channelId = 'rhm_app_updates';
  static const _notificationId = 0x52484d;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );
  bool _initialized = false;

  Future<void> initialize({bool requestPermission = false}) async {
    if (!_initialized) {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      );
      await _plugin.initialize(settings);
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          'RHM App Updates',
          description: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
        ),
      );
      _initialized = true;
    }
    if (requestPermission) {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
    }
  }

  Future<void> showTestNotification() async {
    await initialize(requestPermission: true);
    await _plugin.show(
      _notificationId + 1,
      'اختبار إشعارات تحديث RHM',
      'إشعارات التحديث تعمل على هذا الهاتف.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'RHM App Updates',
          channelDescription: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  Future<bool> notifyIfNew(RhmUpdate update) async {
    final lastNotified = await _storage.read(key: _notifiedVersionKey);
    if (lastNotified == update.version) return false;
    await initialize();
    await _plugin.show(
      _notificationId,
      'يتوفر تحديث جديد لتطبيق RHM',
      'الإصدار ${update.version} متاح. افتح RHM لمراجعة سجل التغييرات والتثبيت.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'RHM App Updates',
          channelDescription: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.status,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      payload: update.releaseUrl,
    );
    await _storage.write(key: _notifiedVersionKey, value: update.version);
    return true;
  }
}


class RhmAppUpdatePreferences {
  RhmAppUpdatePreferences._();

  static final RhmAppUpdatePreferences instance = RhmAppUpdatePreferences._();
  static const _automaticChecksKey = 'rhm.app_update.automatic_checks_enabled';

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );

  Future<bool> isAutomaticCheckEnabled() async {
    try {
      final value = await _storage.read(key: _automaticChecksKey);
      // Preserve the current updater behavior for existing installations.
      return value == null || value == 'true';
    } catch (_) {
      return true;
    }
  }

  Future<void> setAutomaticCheckEnabled(bool enabled) async {
    await _storage.write(
      key: _automaticChecksKey,
      value: enabled ? 'true' : 'false',
    );
  }
}
).hasMatch(manifestDigest) ||
        manifestDigest != expectedDigest) {
      throw const RhmUpdateException(
        'بيان الإصدار لا يطابق النسخة أو الحزمة أو بصمة APK المعلن عنها.',
      );
    }

    final signatureText = utf8.decode(
      signatureResponse.bodyBytes,
      allowMalformed: false,
    ).trim();
    List<int> signatureBytes;
    try {
      signatureBytes = base64Decode(signatureText);
    } on FormatException {
      throw const RhmUpdateException('توقيع بيان الإصدار ليس Base64 صالحًا.');
    }
    if (signatureBytes.isEmpty || signatureBytes.length > 4096) {
      throw const RhmUpdateException('حجم توقيع بيان الإصدار غير صالح.');
    }

    bool verified;
    try {
      verified = await _signerChannel.invokeMethod<bool>(
            'verifyReleaseManifest',
            {
              'apkPath': apk.path,
              'manifestBase64': base64Encode(manifestResponse.bodyBytes),
              'signatureBase64': signatureText,
            },
          ) ??
          false;
    } on PlatformException {
      throw const RhmUpdateException(
        'تعذر التحقق من توقيع بيان الإصدار باستخدام شهادة APK.',
      );
    }
    if (!verified) {
      throw const RhmUpdateException(
        'تم رفض التحديث: توقيع بيان الإصدار لا يطابق شهادة APK.',
      );
    }
  }

  Future<void> verifyInstalledSigningIdentity(String apkPath) async {
    if (apkPath.isEmpty || apkPath.length > 4096) {
      throw const RhmUpdateException('مسار APK غير صالح للتحقق من هوية التوقيع.');
    }
    bool matches;
    try {
      matches = await _signerChannel.invokeMethod<bool>(
            'verifyUpdateSigner',
            {'apkPath': apkPath},
          ) ??
          false;
    } on PlatformException {
      throw const RhmUpdateException(
        'تعذر التحقق من شهادة APK المثبت. لم يتم فتح مثبت Android.',
      );
    }
    if (!matches) {
      throw const RhmUpdateException(
        'تم رفض التحديث: معرّف التطبيق أو شهادة توقيعه لا تتوافق مع النسخة المثبتة.',
      );
    }
  }

  Future<void> downloadAndInstall(
    RhmUpdate update, {
    RhmUpdateProgressCallback? onProgress,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('تحديث APK متاح على Android فقط.');
    }
    final apk = await downloadVerifiedApk(update, onProgress: onProgress);
    try {
      await verifyInstalledSigningIdentity(apk.path);
      if (_cancelRequested) {
        throw const RhmUpdateCancelledException();
      }
    } catch (_) {
      if (await apk.exists()) await apk.delete();
      rethrow;
    }
    final result = await OpenFilex.open(apk.path);
    if (result.type != ResultType.done) {
      throw RhmUpdateException(
        'تعذر فتح مثبت Android: ${result.message}. بقي الملف المحقق في مساحة التطبيق.',
      );
    }
  }

  void close() {
    _closed = true;
    _http.close();
  }
}

class RhmAppUpdateNotifications {
  RhmAppUpdateNotifications._();

  static final RhmAppUpdateNotifications instance =
      RhmAppUpdateNotifications._();

  static const _notifiedVersionKey = 'rhm.app_update.notified_version';
  static const _channelId = 'rhm_app_updates';
  static const _notificationId = 0x52484d;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );
  bool _initialized = false;

  Future<void> initialize({bool requestPermission = false}) async {
    if (!_initialized) {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      );
      await _plugin.initialize(settings);
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          'RHM App Updates',
          description: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
        ),
      );
      _initialized = true;
    }
    if (requestPermission) {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
    }
  }

  Future<void> showTestNotification() async {
    await initialize(requestPermission: true);
    await _plugin.show(
      _notificationId + 1,
      'اختبار إشعارات تحديث RHM',
      'إشعارات التحديث تعمل على هذا الهاتف.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'RHM App Updates',
          channelDescription: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  Future<bool> notifyIfNew(RhmUpdate update) async {
    final lastNotified = await _storage.read(key: _notifiedVersionKey);
    if (lastNotified == update.version) return false;
    await initialize();
    await _plugin.show(
      _notificationId,
      'يتوفر تحديث جديد لتطبيق RHM',
      'الإصدار ${update.version} متاح. افتح RHM لمراجعة سجل التغييرات والتثبيت.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'RHM App Updates',
          channelDescription: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.status,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      payload: update.releaseUrl,
    );
    await _storage.write(key: _notifiedVersionKey, value: update.version);
    return true;
  }
}


class RhmAppUpdatePreferences {
  RhmAppUpdatePreferences._();

  static final RhmAppUpdatePreferences instance = RhmAppUpdatePreferences._();
  static const _automaticChecksKey = 'rhm.app_update.automatic_checks_enabled';

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );

  Future<bool> isAutomaticCheckEnabled() async {
    try {
      final value = await _storage.read(key: _automaticChecksKey);
      // Preserve the current updater behavior for existing installations.
      return value == null || value == 'true';
    } catch (_) {
      return true;
    }
  }

  Future<void> setAutomaticCheckEnabled(bool enabled) async {
    await _storage.write(
      key: _automaticChecksKey,
      value: enabled ? 'true' : 'false',
    );
  }
}
,
    );
    if (root['schema_version'] != 1 ||
        root['platform'] != 'android' ||
        root['abi'] != 'arm64-v8a' ||
        root['channel'] != 'stable' ||
        dependencies is! List ||
        dependencies.isNotEmpty ||
        minimumAppVersion is! String ||
        !canonicalVersionPattern.hasMatch(minimumAppVersion) ||
        RhmUpdateService.isNewerVersion(
          minimumAppVersion,
          update.installedVersion,
        ) ||
        RhmUpdateService.isNewerVersion(
          minimumAppVersion,
          update.version,
        ) ||
        root['tag_name'] != update.tagName ||
        root['version'] != update.version ||
        root['package_name'] != 'com.rhm.rhm_mobile' ||
        apkRecord['name'] != 'app-release.apk' ||
        manifestSize is! int ||
        manifestSize != update.apkSize ||
        await apk.length() != update.apkSize ||
        manifestDigest is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(manifestDigest) ||
        manifestDigest != expectedDigest) {
      throw const RhmUpdateException(
        'بيان الإصدار لا يطابق المنصة أو ABI أو القناة أو الحد الأدنى للإصدار أو بصمة APK.',
      );
    }

    final signatureText = utf8.decode(
      signatureResponse.bodyBytes,
      allowMalformed: false,
    ).trim();
    List<int> signatureBytes;
    try {
      signatureBytes = base64Decode(signatureText);
    } on FormatException {
      throw const RhmUpdateException('توقيع بيان الإصدار ليس Base64 صالحًا.');
    }
    if (signatureBytes.isEmpty || signatureBytes.length > 4096) {
      throw const RhmUpdateException('حجم توقيع بيان الإصدار غير صالح.');
    }

    bool verified;
    try {
      verified = await _signerChannel.invokeMethod<bool>(
            'verifyReleaseManifest',
            {
              'apkPath': apk.path,
              'manifestBase64': base64Encode(manifestResponse.bodyBytes),
              'signatureBase64': signatureText,
            },
          ) ??
          false;
    } on PlatformException {
      throw const RhmUpdateException(
        'تعذر التحقق من توقيع بيان الإصدار باستخدام شهادة APK.',
      );
    }
    if (!verified) {
      throw const RhmUpdateException(
        'تم رفض التحديث: توقيع بيان الإصدار لا يطابق شهادة APK.',
      );
    }
  }

  Future<void> verifyInstalledSigningIdentity(String apkPath) async {
    if (apkPath.isEmpty || apkPath.length > 4096) {
      throw const RhmUpdateException('مسار APK غير صالح للتحقق من هوية التوقيع.');
    }
    bool matches;
    try {
      matches = await _signerChannel.invokeMethod<bool>(
            'verifyUpdateSigner',
            {'apkPath': apkPath},
          ) ??
          false;
    } on PlatformException {
      throw const RhmUpdateException(
        'تعذر التحقق من شهادة APK المثبت. لم يتم فتح مثبت Android.',
      );
    }
    if (!matches) {
      throw const RhmUpdateException(
        'تم رفض التحديث: معرّف التطبيق أو شهادة توقيعه لا تتوافق مع النسخة المثبتة.',
      );
    }
  }

  Future<void> downloadAndInstall(
    RhmUpdate update, {
    RhmUpdateProgressCallback? onProgress,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('تحديث APK متاح على Android فقط.');
    }
    final apk = await downloadVerifiedApk(update, onProgress: onProgress);
    try {
      await verifyInstalledSigningIdentity(apk.path);
      if (_cancelRequested) {
        throw const RhmUpdateCancelledException();
      }
    } catch (_) {
      if (await apk.exists()) await apk.delete();
      rethrow;
    }
    final result = await OpenFilex.open(apk.path);
    if (result.type != ResultType.done) {
      throw RhmUpdateException(
        'تعذر فتح مثبت Android: ${result.message}. بقي الملف المحقق في مساحة التطبيق.',
      );
    }
  }

  void close() {
    _closed = true;
    _http.close();
  }
}

class RhmAppUpdateNotifications {
  RhmAppUpdateNotifications._();

  static final RhmAppUpdateNotifications instance =
      RhmAppUpdateNotifications._();

  static const _notifiedVersionKey = 'rhm.app_update.notified_version';
  static const _channelId = 'rhm_app_updates';
  static const _notificationId = 0x52484d;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );
  bool _initialized = false;

  Future<void> initialize({bool requestPermission = false}) async {
    if (!_initialized) {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      );
      await _plugin.initialize(settings);
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          'RHM App Updates',
          description: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
        ),
      );
      _initialized = true;
    }
    if (requestPermission) {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
    }
  }

  Future<void> showTestNotification() async {
    await initialize(requestPermission: true);
    await _plugin.show(
      _notificationId + 1,
      'اختبار إشعارات تحديث RHM',
      'إشعارات التحديث تعمل على هذا الهاتف.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'RHM App Updates',
          channelDescription: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  Future<bool> notifyIfNew(RhmUpdate update) async {
    final lastNotified = await _storage.read(key: _notifiedVersionKey);
    if (lastNotified == update.version) return false;
    await initialize();
    await _plugin.show(
      _notificationId,
      'يتوفر تحديث جديد لتطبيق RHM',
      'الإصدار ${update.version} متاح. افتح RHM لمراجعة سجل التغييرات والتثبيت.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'RHM App Updates',
          channelDescription: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.status,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      payload: update.releaseUrl,
    );
    await _storage.write(key: _notifiedVersionKey, value: update.version);
    return true;
  }
}


class RhmAppUpdatePreferences {
  RhmAppUpdatePreferences._();

  static final RhmAppUpdatePreferences instance = RhmAppUpdatePreferences._();
  static const _automaticChecksKey = 'rhm.app_update.automatic_checks_enabled';

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );

  Future<bool> isAutomaticCheckEnabled() async {
    try {
      final value = await _storage.read(key: _automaticChecksKey);
      // Preserve the current updater behavior for existing installations.
      return value == null || value == 'true';
    } catch (_) {
      return true;
    }
  }

  Future<void> setAutomaticCheckEnabled(bool enabled) async {
    await _storage.write(
      key: _automaticChecksKey,
      value: enabled ? 'true' : 'false',
    );
  }
}
;
    if (root['schema_version'] != 1 ||
        root['platform'] != 'android' ||
        root['abi'] != 'arm64-v8a' ||
        root['channel'] != 'stable' ||
        dependencies is! List ||
        dependencies.isNotEmpty ||
        minimumAppVersion is! String ||
        !RegExp(canonicalVersionPattern).hasMatch(minimumAppVersion) ||
        RhmUpdateService.isNewerVersion(
          minimumAppVersion,
          update.installedVersion,
        ) ||
        RhmUpdateService.isNewerVersion(
          minimumAppVersion,
          update.version,
        ) ||
        root['tag_name'] != update.tagName ||
        root['version'] != update.version ||
        root['package_name'] != 'com.rhm.rhm_mobile' ||
        apkRecord['name'] != 'app-release.apk' ||
        manifestSize is! int ||
        manifestSize != update.apkSize ||
        await apk.length() != update.apkSize ||
        manifestDigest is! String ||
        !RegExp(r'^[a-f0-9]{64}
      throw const RhmUpdateException(
        'بيان الإصدار لا يطابق النسخة أو الحزمة أو بصمة APK المعلن عنها.',
      );
    }

    final signatureText = utf8.decode(
      signatureResponse.bodyBytes,
      allowMalformed: false,
    ).trim();
    List<int> signatureBytes;
    try {
      signatureBytes = base64Decode(signatureText);
    } on FormatException {
      throw const RhmUpdateException('توقيع بيان الإصدار ليس Base64 صالحًا.');
    }
    if (signatureBytes.isEmpty || signatureBytes.length > 4096) {
      throw const RhmUpdateException('حجم توقيع بيان الإصدار غير صالح.');
    }

    bool verified;
    try {
      verified = await _signerChannel.invokeMethod<bool>(
            'verifyReleaseManifest',
            {
              'apkPath': apk.path,
              'manifestBase64': base64Encode(manifestResponse.bodyBytes),
              'signatureBase64': signatureText,
            },
          ) ??
          false;
    } on PlatformException {
      throw const RhmUpdateException(
        'تعذر التحقق من توقيع بيان الإصدار باستخدام شهادة APK.',
      );
    }
    if (!verified) {
      throw const RhmUpdateException(
        'تم رفض التحديث: توقيع بيان الإصدار لا يطابق شهادة APK.',
      );
    }
  }

  Future<void> verifyInstalledSigningIdentity(String apkPath) async {
    if (apkPath.isEmpty || apkPath.length > 4096) {
      throw const RhmUpdateException('مسار APK غير صالح للتحقق من هوية التوقيع.');
    }
    bool matches;
    try {
      matches = await _signerChannel.invokeMethod<bool>(
            'verifyUpdateSigner',
            {'apkPath': apkPath},
          ) ??
          false;
    } on PlatformException {
      throw const RhmUpdateException(
        'تعذر التحقق من شهادة APK المثبت. لم يتم فتح مثبت Android.',
      );
    }
    if (!matches) {
      throw const RhmUpdateException(
        'تم رفض التحديث: معرّف التطبيق أو شهادة توقيعه لا تتوافق مع النسخة المثبتة.',
      );
    }
  }

  Future<void> downloadAndInstall(
    RhmUpdate update, {
    RhmUpdateProgressCallback? onProgress,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('تحديث APK متاح على Android فقط.');
    }
    final apk = await downloadVerifiedApk(update, onProgress: onProgress);
    try {
      await verifyInstalledSigningIdentity(apk.path);
      if (_cancelRequested) {
        throw const RhmUpdateCancelledException();
      }
    } catch (_) {
      if (await apk.exists()) await apk.delete();
      rethrow;
    }
    final result = await OpenFilex.open(apk.path);
    if (result.type != ResultType.done) {
      throw RhmUpdateException(
        'تعذر فتح مثبت Android: ${result.message}. بقي الملف المحقق في مساحة التطبيق.',
      );
    }
  }

  void close() {
    _closed = true;
    _http.close();
  }
}

class RhmAppUpdateNotifications {
  RhmAppUpdateNotifications._();

  static final RhmAppUpdateNotifications instance =
      RhmAppUpdateNotifications._();

  static const _notifiedVersionKey = 'rhm.app_update.notified_version';
  static const _channelId = 'rhm_app_updates';
  static const _notificationId = 0x52484d;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );
  bool _initialized = false;

  Future<void> initialize({bool requestPermission = false}) async {
    if (!_initialized) {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      );
      await _plugin.initialize(settings);
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          'RHM App Updates',
          description: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
        ),
      );
      _initialized = true;
    }
    if (requestPermission) {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
    }
  }

  Future<void> showTestNotification() async {
    await initialize(requestPermission: true);
    await _plugin.show(
      _notificationId + 1,
      'اختبار إشعارات تحديث RHM',
      'إشعارات التحديث تعمل على هذا الهاتف.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'RHM App Updates',
          channelDescription: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  Future<bool> notifyIfNew(RhmUpdate update) async {
    final lastNotified = await _storage.read(key: _notifiedVersionKey);
    if (lastNotified == update.version) return false;
    await initialize();
    await _plugin.show(
      _notificationId,
      'يتوفر تحديث جديد لتطبيق RHM',
      'الإصدار ${update.version} متاح. افتح RHM لمراجعة سجل التغييرات والتثبيت.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'RHM App Updates',
          channelDescription: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.status,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      payload: update.releaseUrl,
    );
    await _storage.write(key: _notifiedVersionKey, value: update.version);
    return true;
  }
}


class RhmAppUpdatePreferences {
  RhmAppUpdatePreferences._();

  static final RhmAppUpdatePreferences instance = RhmAppUpdatePreferences._();
  static const _automaticChecksKey = 'rhm.app_update.automatic_checks_enabled';

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );

  Future<bool> isAutomaticCheckEnabled() async {
    try {
      final value = await _storage.read(key: _automaticChecksKey);
      // Preserve the current updater behavior for existing installations.
      return value == null || value == 'true';
    } catch (_) {
      return true;
    }
  }

  Future<void> setAutomaticCheckEnabled(bool enabled) async {
    await _storage.write(
      key: _automaticChecksKey,
      value: enabled ? 'true' : 'false',
    );
  }
}
).hasMatch(manifestDigest) ||
        manifestDigest != expectedDigest) {
      throw const RhmUpdateException(
        'بيان الإصدار لا يطابق النسخة أو الحزمة أو بصمة APK المعلن عنها.',
      );
    }

    final signatureText = utf8.decode(
      signatureResponse.bodyBytes,
      allowMalformed: false,
    ).trim();
    List<int> signatureBytes;
    try {
      signatureBytes = base64Decode(signatureText);
    } on FormatException {
      throw const RhmUpdateException('توقيع بيان الإصدار ليس Base64 صالحًا.');
    }
    if (signatureBytes.isEmpty || signatureBytes.length > 4096) {
      throw const RhmUpdateException('حجم توقيع بيان الإصدار غير صالح.');
    }

    bool verified;
    try {
      verified = await _signerChannel.invokeMethod<bool>(
            'verifyReleaseManifest',
            {
              'apkPath': apk.path,
              'manifestBase64': base64Encode(manifestResponse.bodyBytes),
              'signatureBase64': signatureText,
            },
          ) ??
          false;
    } on PlatformException {
      throw const RhmUpdateException(
        'تعذر التحقق من توقيع بيان الإصدار باستخدام شهادة APK.',
      );
    }
    if (!verified) {
      throw const RhmUpdateException(
        'تم رفض التحديث: توقيع بيان الإصدار لا يطابق شهادة APK.',
      );
    }
  }

  Future<void> verifyInstalledSigningIdentity(String apkPath) async {
    if (apkPath.isEmpty || apkPath.length > 4096) {
      throw const RhmUpdateException('مسار APK غير صالح للتحقق من هوية التوقيع.');
    }
    bool matches;
    try {
      matches = await _signerChannel.invokeMethod<bool>(
            'verifyUpdateSigner',
            {'apkPath': apkPath},
          ) ??
          false;
    } on PlatformException {
      throw const RhmUpdateException(
        'تعذر التحقق من شهادة APK المثبت. لم يتم فتح مثبت Android.',
      );
    }
    if (!matches) {
      throw const RhmUpdateException(
        'تم رفض التحديث: معرّف التطبيق أو شهادة توقيعه لا تتوافق مع النسخة المثبتة.',
      );
    }
  }

  Future<void> downloadAndInstall(
    RhmUpdate update, {
    RhmUpdateProgressCallback? onProgress,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('تحديث APK متاح على Android فقط.');
    }
    final apk = await downloadVerifiedApk(update, onProgress: onProgress);
    try {
      await verifyInstalledSigningIdentity(apk.path);
      if (_cancelRequested) {
        throw const RhmUpdateCancelledException();
      }
    } catch (_) {
      if (await apk.exists()) await apk.delete();
      rethrow;
    }
    final result = await OpenFilex.open(apk.path);
    if (result.type != ResultType.done) {
      throw RhmUpdateException(
        'تعذر فتح مثبت Android: ${result.message}. بقي الملف المحقق في مساحة التطبيق.',
      );
    }
  }

  void close() {
    _closed = true;
    _http.close();
  }
}

class RhmAppUpdateNotifications {
  RhmAppUpdateNotifications._();

  static final RhmAppUpdateNotifications instance =
      RhmAppUpdateNotifications._();

  static const _notifiedVersionKey = 'rhm.app_update.notified_version';
  static const _channelId = 'rhm_app_updates';
  static const _notificationId = 0x52484d;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );
  bool _initialized = false;

  Future<void> initialize({bool requestPermission = false}) async {
    if (!_initialized) {
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      );
      await _plugin.initialize(settings);
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          'RHM App Updates',
          description: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
        ),
      );
      _initialized = true;
    }
    if (requestPermission) {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
    }
  }

  Future<void> showTestNotification() async {
    await initialize(requestPermission: true);
    await _plugin.show(
      _notificationId + 1,
      'اختبار إشعارات تحديث RHM',
      'إشعارات التحديث تعمل على هذا الهاتف.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'RHM App Updates',
          channelDescription: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  Future<bool> notifyIfNew(RhmUpdate update) async {
    final lastNotified = await _storage.read(key: _notifiedVersionKey);
    if (lastNotified == update.version) return false;
    await initialize();
    await _plugin.show(
      _notificationId,
      'يتوفر تحديث جديد لتطبيق RHM',
      'الإصدار ${update.version} متاح. افتح RHM لمراجعة سجل التغييرات والتثبيت.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'RHM App Updates',
          channelDescription: 'Notifications about new RHM Android app releases.',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.status,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      payload: update.releaseUrl,
    );
    await _storage.write(key: _notifiedVersionKey, value: update.version);
    return true;
  }
}


class RhmAppUpdatePreferences {
  RhmAppUpdatePreferences._();

  static final RhmAppUpdatePreferences instance = RhmAppUpdatePreferences._();
  static const _automaticChecksKey = 'rhm.app_update.automatic_checks_enabled';

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(
      resetOnError: false,
      migrateOnAlgorithmChange: true,
      migrateWithBackup: true,
    ),
  );

  Future<bool> isAutomaticCheckEnabled() async {
    try {
      final value = await _storage.read(key: _automaticChecksKey);
      // Preserve the current updater behavior for existing installations.
      return value == null || value == 'true';
    } catch (_) {
      return true;
    }
  }

  Future<void> setAutomaticCheckEnabled(bool enabled) async {
    await _storage.write(
      key: _automaticChecksKey,
      value: enabled ? 'true' : 'false',
    );
  }
}
