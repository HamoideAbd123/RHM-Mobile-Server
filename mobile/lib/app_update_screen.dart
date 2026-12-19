import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'update_service.dart';

class RhmAppUpdateScreen extends StatefulWidget {
  const RhmAppUpdateScreen({super.key});

  @override
  State<RhmAppUpdateScreen> createState() => _RhmAppUpdateScreenState();
}

class _RhmAppUpdateScreenState extends State<RhmAppUpdateScreen> {
  final RhmUpdateService _updater = RhmUpdateService();

  PackageInfo? _packageInfo;
  RhmUpdate? _availableUpdate;
  bool _loading = true;
  bool _checking = false;
  bool _downloading = false;
  bool _automaticChecksEnabled = true;
  bool _wifiOnlyDownloadsEnabled = false;
  bool _testingNotification = false;
  double? _downloadProgress;
  DateTime? _lastCheckedAt;
  String? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _updater.close();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    try {
      final values = await Future.wait<Object>([
        PackageInfo.fromPlatform(),
        RhmAppUpdatePreferences.instance.isAutomaticCheckEnabled(),
        RhmAppUpdatePreferences.instance.isWifiOnlyDownloadsEnabled(),
      ]);
      if (!mounted) return;
      setState(() {
        _packageInfo = values[0] as PackageInfo;
        _automaticChecksEnabled = values[1] as bool;
        _wifiOnlyDownloadsEnabled = values[2] as bool;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'تعذر قراءة معلومات التطبيق أو إعدادات التحديث: $error';
        _loading = false;
      });
    }
  }

  Future<void> _setAutomaticChecks(bool enabled) async {
    final previous = _automaticChecksEnabled;
    setState(() {
      _automaticChecksEnabled = enabled;
      _error = null;
      _status = null;
    });
    try {
      await RhmAppUpdatePreferences.instance
          .setAutomaticCheckEnabled(enabled);
      if (!mounted) return;
      setState(() {
        _status = enabled
            ? 'تم تفعيل الفحص التلقائي.'
            : 'تم إيقاف الفحص التلقائي. يمكنك الفحص يدوياً في أي وقت.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _automaticChecksEnabled = previous;
        _error = 'تعذر حفظ إعداد الفحص التلقائي: $error';
      });
    }
  }

  Future<void> _setWifiOnlyDownloads(bool enabled) async {
    final previous = _wifiOnlyDownloadsEnabled;
    setState(() {
      _wifiOnlyDownloadsEnabled = enabled;
      _error = null;
      _status = null;
    });
    try {
      await RhmAppUpdatePreferences.instance
          .setWifiOnlyDownloadsEnabled(enabled);
      if (!mounted) return;
      setState(() {
        _status = enabled
            ? 'تم تفعيل شرط Wi-Fi لتنزيل APK. يعيد RHM التحقق أثناء استقبال البيانات ويلغي التنزيل إذا لم يعد اتصال Wi-Fi مؤكداً.'
            : 'تم إيقاف شرط Wi-Fi لتنزيل APK.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _wifiOnlyDownloadsEnabled = previous;
        _error = 'تعذر حفظ إعداد Wi-Fi فقط: $error';
      });
    }
  }

  Future<void> _checkNow() async {
    if (_checking || _downloading) return;
    setState(() {
      _checking = true;
      _error = null;
      _status = 'جارٍ الاتصال بـ GitHub والتحقق من أحدث إصدار مستقر…';
      _availableUpdate = null;
    });
    try {
      final info = _packageInfo ?? await PackageInfo.fromPlatform();
      final update = await _updater.checkForUpdate(
        currentVersion: info.version,
      );
      if (!mounted) return;
      setState(() {
        _packageInfo = info;
        _availableUpdate = update;
        _lastCheckedAt = DateTime.now();
        _status = update == null
            ? 'التطبيق محدّث؛ لا يوجد إصدار مستقر أحدث.'
            : 'عُثر على إصدار جديد وجاهز للمراجعة.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _downloadAndInstall() async {
    final update = _availableUpdate;
    if (update == null || _downloading) return;
    setState(() {
      _downloading = true;
      _downloadProgress = 0;
      _error = null;
      _status = 'جارٍ تنزيل APK والتحقق من SHA-256…';
    });
    try {
      await _updater.downloadAndInstall(
        update,
        wifiOnly: _wifiOnlyDownloadsEnabled,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _downloadProgress = total <= 0
                ? null
                : (received / total).clamp(0, 1).toDouble();
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _status =
            'تم التحقق من APK وفتح مثبت Android. أكمل التثبيت من نافذة النظام.';
        _downloadProgress = 1;
      });
    } on RhmUpdateCancelledException {
      if (mounted) setState(() => _status = 'تم إلغاء التنزيل.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _cancelDownload() async {
    await _updater.cancelDownload();
    if (mounted) setState(() => _status = 'جارٍ إلغاء التنزيل…');
  }

  Future<void> _testNotification() async {
    if (_testingNotification) return;
    setState(() {
      _testingNotification = true;
      _error = null;
      _status = 'جارٍ طلب إذن الإشعارات وإرسال إشعار تجريبي…';
    });
    try {
      await RhmAppUpdateNotifications.instance.showTestNotification();
      if (mounted) {
        setState(() => _status =
            'تم إرسال الإشعار التجريبي. تحقق من لوحة إشعارات Android.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'تعذر إرسال الإشعار التجريبي: $error');
    } finally {
      if (mounted) setState(() => _testingNotification = false);
    }
  }

  String _formatBytes(int bytes) {
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final update = _availableUpdate;
    final info = _packageInfo;
    return Scaffold(
      appBar: AppBar(title: const Text('التحديثات التلقائية')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.phone_android_outlined),
                            SizedBox(width: 10),
                            Text(
                              'نسخة التطبيق المثبتة',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          info == null
                              ? 'تعذر تحديد الإصدار'
                              : '${info.version} (build ${info.buildNumber})',
                          style: Theme.of(context).textTheme.headlineSmall,
                          textDirection: TextDirection.ltr,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          info?.packageName ?? 'Package ID غير متاح',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          textDirection: TextDirection.ltr,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    secondary: const Icon(Icons.autorenew),
                    title: const Text('تفعيل الفحص التلقائي'),
                    subtitle: const Text(
                      'يفحص RHM عند التشغيل، وكل 6 ساعات أثناء استخدامه، '
                      'ويطلب فحصاً دورياً في الخلفية كل 12 ساعة تقريباً.',
                    ),
                    value: _automaticChecksEnabled,
                    onChanged: _checking || _downloading
                        ? null
                        : _setAutomaticChecks,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    secondary: const Icon(Icons.wifi),
                    title: const Text('تنزيل APK عبر Wi-Fi فقط'),
                    subtitle: const Text(
                      'يتحقق RHM من اتصال Wi-Fi قبل التنزيل وأثناء استقبال البيانات. '
                      'إذا تعذر تأكيد Wi-Fi يتوقف التنزيل ويحتفظ بالجزء الآمن للاستكمال لاحقاً. '
                      'قد تكون بعض البيانات قيد النقل لحظة تغيّر الشبكة.',
                    ),
                    value: _wifiOnlyDownloadsEnabled,
                    onChanged: _downloading
                        ? null
                        : _setWifiOnlyDownloads,
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'اختبار الاتصال والتحديث',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'اضغط على الفحص الآن للتأكد من وصول التطبيق إلى GitHub '
                          'وقراءة أحدث إصدار مستقر. لا يحتاج هذا الاختبار إلى '
                          'تشغيل خادم RHM المحلي أو إدخال مفتاح API.',
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: _checking || _downloading ? null : _checkNow,
                          icon: _checking
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.refresh),
                          label: Text(_checking ? 'جارٍ الفحص…' : 'فحص التحديثات الآن'),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _testingNotification
                              ? null
                              : _testNotification,
                          icon: const Icon(Icons.notifications_active_outlined),
                          label: Text(
                            _testingNotification
                                ? 'جارٍ إرسال الإشعار…'
                                : 'اختبار إشعار التحديث',
                          ),
                        ),
                        if (_lastCheckedAt != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            'آخر فحص يدوي: ${_lastCheckedAt!.toLocal()}',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_status != null) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.info_outline),
                      title: Text(_status!),
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: Icon(
                        Icons.error_outline,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      title: Text(_error!),
                    ),
                  ),
                ],
                if (update != null) ...[
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.system_update_alt),
                              SizedBox(width: 10),
                              Text(
                                'تحديث متاح',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'الإصدار ${update.version}',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 4),
                          Text('حجم APK: ${_formatBytes(update.apkSize)}'),
                          if (update.publishedAt != null)
                            Text(
                              'تاريخ النشر: ${update.publishedAt!.toLocal()}',
                            ),
                          const Divider(height: 24),
                          const Text(
                            'سجل التغييرات',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 8),
                          SelectableText(
                            update.releaseNotes.trim().isEmpty
                                ? 'لم يرفق هذا الإصدار سجل تغييرات.'
                                : update.releaseNotes,
                          ),
                          const SizedBox(height: 16),
                          if (_downloading) ...[
                            LinearProgressIndicator(value: _downloadProgress),
                            const SizedBox(height: 8),
                            Text(
                              _downloadProgress == null
                                  ? 'جارٍ تنزيل الملفات…'
                                  : 'اكتمل ${(_downloadProgress! * 100).toStringAsFixed(0)}%',
                            ),
                            TextButton.icon(
                              onPressed: _cancelDownload,
                              icon: const Icon(Icons.close),
                              label: const Text('إلغاء التنزيل'),
                            ),
                          ] else
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                onPressed: _downloadAndInstall,
                                icon: const Icon(Icons.download),
                                label: const Text('تنزيل والتحقق وفتح المثبّت'),
                              ),
                            ),
                          const SizedBox(height: 8),
                          Text(
                            'سيُتحقق من حجم APK وSHA-256 وتوافق شهادة توقيعه مع التطبيق المثبت '
                            'قبل فتح المثبّت. سيطلب Android موافقتك لإكمال التثبيت.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'ملاحظة: الفحص التلقائي لا يعني تثبيتاً صامتاً. '
                      'قد يؤجل Android مهام الخلفية بسبب البطارية أو قيود الشبكة، '
                      'وقد تحتاج إلى السماح لـ RHM بتثبيت التطبيقات من هذا المصدر.',
                      style: TextStyle(fontSize: 12, height: 1.6),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
