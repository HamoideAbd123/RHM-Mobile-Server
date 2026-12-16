import 'package:material_ui/material_ui.dart';

import 'embedded_python_probe.dart';
import 'rhm_theme.dart';

class RhmAndroidRuntimeScreen extends StatefulWidget {
  const RhmAndroidRuntimeScreen({
    super.key,
    this.onServerStarted,
    this.onServerStopped,
  });

  final Future<void> Function()? onServerStarted;
  final Future<void> Function()? onServerStopped;

  @override
  State<RhmAndroidRuntimeScreen> createState() =>
      _RhmAndroidRuntimeScreenState();
}

class _RhmAndroidRuntimeScreenState extends State<RhmAndroidRuntimeScreen>
    with WidgetsBindingObserver {
  String _state = 'unknown';
  String? _baseUrl;
  String? _schemaRevision;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    if (mounted) setState(() => _loading = true);
    try {
      final status = await RhmEmbeddedPythonProbe.serverStatus();
      if (!mounted) return;
      setState(() {
        _state = status['status']?.toString() ?? 'unknown';
        _baseUrl = status['baseUrl']?.toString();
        _schemaRevision = status['coreSchemaRevision']?.toString();
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _state = 'unavailable';
        _baseUrl = null;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final status = await RhmEmbeddedPythonProbe.startServer();
      // The bearer token is regenerated after a stop. Ask the parent chat
      // screen to replace its API client before reporting the server ready.
      await widget.onServerStarted?.call();
      final health = await RhmEmbeddedPythonProbe.checkRuntimeEndpoint();
      if (!mounted) return;
      setState(() {
        _state = status['status']?.toString() ?? 'running';
        _baseUrl = status['baseUrl']?.toString();
        _schemaRevision = health['core_schema_revision']?.toString();
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _state = 'failed';
          _error = 'تعذر بدء FastAPI المحلي أو التحقق من SQLite.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await RhmEmbeddedPythonProbe.stopServer();
      await widget.onServerStopped?.call();
      if (!mounted) return;
      setState(() {
        _state = 'stopped';
        _baseUrl = null;
        _schemaRevision = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر إيقاف الخادم المحلي بأمان.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final health = await RhmEmbeddedPythonProbe.checkRuntimeEndpoint();
      if (!mounted) return;
      setState(() {
        _state = 'running';
        _schemaRevision = health['core_schema_revision']?.toString();
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'فشل فحص HTTP المحلي أو مصادقة الخادم.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final running = _state == 'running';
    final tokens = Theme.of(context).extension<RhmUiTokens>()!;
    return Scaffold(
      appBar: AppBar(
        title: const Text('خادم RHM المحلي'),
        actions: [
          IconButton(
            tooltip: 'تحديث الحالة',
            onPressed: _loading || _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              running ? Icons.monitor_heart : Icons.pause_circle_outline,
                              color: running ? tokens.success : tokens.muted,
                              size: 30,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                running ? 'الخادم المضمّن يعمل' : 'الخادم المضمّن متوقف',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'يشغّل تطبيق RHM خادم FastAPI داخل Android، ويستخدم SQLite في مساحة التطبيق الخاصة. يستمع الخادم إلى 127.0.0.1 فقط.',
                        ),
                        if (_baseUrl != null) ...[
                          const SizedBox(height: 8),
                          Text(_baseUrl!, textDirection: TextDirection.ltr),
                        ],
                        if (_schemaRevision != null) ...[
                          const SizedBox(height: 6),
                          Text('إصدار قاعدة البيانات: $_schemaRevision'),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _error!,
                            style: TextStyle(color: Theme.of(context).colorScheme.error),
                          ),
                        ],
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: _busy || running ? null : _start,
                                icon: const Icon(Icons.play_arrow),
                                label: const Text('تشغيل'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _busy || !running ? null : _stop,
                                icon: const Icon(Icons.stop),
                                label: const Text('إيقاف'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _busy || !running ? null : _check,
                          icon: const Icon(Icons.wifi_tethering),
                          label: const Text('اختبار الاتصال والمصادقة'),
                        ),
                        if (_busy) ...[
                          const SizedBox(height: 10),
                          const LinearProgressIndicator(),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'الخادم يعمل أثناء استخدام التطبيق ولا يعتمد على Termux أو PRoot. لا نعد بتشغيل مستمر بعد إغلاق التطبيق أو إيقاف Android له، ولا توجد خدمة إقلاع تلقائي في هذا المسار.',
                      style: TextStyle(fontSize: 13, height: 1.6),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
