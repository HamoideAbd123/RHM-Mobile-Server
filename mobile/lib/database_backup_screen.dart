import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'embedded_python_probe.dart';

class RhmDatabaseBackupScreen extends StatefulWidget {
  const RhmDatabaseBackupScreen({
    super.key,
    required this.onRuntimeRecovered,
  });

  final Future<void> Function() onRuntimeRecovered;

  @override
  State<RhmDatabaseBackupScreen> createState() => _RhmDatabaseBackupScreenState();
}

class _RhmDatabaseBackupScreenState extends State<RhmDatabaseBackupScreen> {
  final _passphrase = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false;
  bool _obscurePassphrase = true;
  String? _status;
  String? _error;

  @override
  void dispose() {
    _passphrase.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  String _safeError(Object error) {
    if (error is PlatformException) {
      return error.message ?? 'تعذر إكمال عملية النسخ الاحتياطي.';
    }
    if (error is FileSystemException) {
      return 'تعذر الوصول إلى الملف المحدد. تحقق من صلاحية الملف ومساحة التخزين.';
    }
    return 'تعذر إكمال العملية. لم يتم عرض كلمة المرور أو محتوى النسخة.';
  }

  bool _validatePassphrase({required bool confirm}) {
    final value = _passphrase.text;
    if (value.length < 12) {
      setState(() {
        _error = 'استخدم كلمة مرور طويلة لا تقل عن 12 حرفاً.';
        _status = null;
      });
      return false;
    }
    if (value.length > 1024) {
      setState(() {
        _error = 'كلمة المرور طويلة جداً؛ الحد الأقصى 1024 حرفاً.';
        _status = null;
      });
      return false;
    }
    if (confirm && value != _confirmation.text) {
      setState(() {
        _error = 'كلمتا المرور غير متطابقتين.';
        _status = null;
      });
      return false;
    }
    return true;
  }

  Future<void> _recoverRuntime() async {
    try {
      await widget.onRuntimeRecovered();
    } catch (_) {
      if (mounted) {
        setState(() {
          _status = 'اكتملت عملية الملف، لكن تعذرت إعادة تشغيل خادم RHM. افتح صفحة المضيف المحلي وأعد تشغيله.';
        });
      }
    }
  }

  Future<void> _exportBackup() async {
    if (_busy || !_validatePassphrase(confirm: true)) return;
    setState(() {
      _busy = true;
      _error = null;
      _status = 'جارٍ تجميع قاعدة البيانات والملفات المحلية ثم تشفير الحزمة وحفظها في Downloads/RHM…';
    });

    try {
      final result = await RhmEmbeddedPythonProbe.exportDatabaseBackup(
        _passphrase.text,
      );
      if (!mounted) return;
      setState(() {
        _status =
            'تم إنشاء النسخة المشفّرة: ${result['fileName']}. الحجم: ${result['encryptedSize']} بايت، وتشمل ${result['fileCount']} ملفاً محلياً. احفظ كلمة المرور في مكان آمن؛ لا يمكن استعادة النسخة دونها.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    } finally {
      await _recoverRuntime();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreBackup() async {
    if (_busy || !_validatePassphrase(confirm: false)) return;
    FilePickerResult? selection;
    try {
      selection = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['rhmbak'],
        allowMultiple: false,
        withData: false,
      );
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
      return;
    }

    if (selection == null || selection.files.isEmpty || !mounted) return;
    final file = selection.files.single;
    final sourcePath = file.path ?? '';
    if (sourcePath.isEmpty) {
      setState(() => _error = 'تعذر الحصول على مسار الملف المختار. انسخه إلى ذاكرة الهاتف ثم اختره مجدداً.');
      return;
    }

    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('استعادة نسخة RHM'),
        content: const Text(
          'سيتم استبدال قاعدة بيانات RHM وجميع الملفات المحلية بمحتويات النسخة المختارة. لن تبقى تغييرات أو ملفات RHM أُضيفت بعد إنشاء النسخة. مفاتيح مزوّدي الذكاء الاصطناعي غير مشمولة في النسخة ولن تتغير بالاستعادة. سيحتفظ التطبيق بنسخة استرداد محلية من الحالة السابقة قبل الاستبدال. لا تُغلق التطبيق أثناء العملية.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('استعادة النسخة كاملة'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
      _status = 'جارٍ فك تشفير النسخة والتحقق من سلامة SQLite…';
    });
    try {
      final result = await RhmEmbeddedPythonProbe.restoreDatabaseBackup(
        sourcePath: sourcePath,
        passphrase: _passphrase.text,
      );
      if (!mounted) return;
      setState(() {
        _status = result['recoveryCopyCreated'] == true
            ? 'تمت استعادة النسخة كاملة و${result['fileCount']} ملفاً محلياً والتحقق من سلامتها. احتفظ التطبيق بنسخة استرداد من البيانات السابقة.'
            : 'تمت استعادة قاعدة البيانات و${result['fileCount']} ملفاً محلياً والتحقق من سلامتها.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = _safeError(error));
    } finally {
      await _recoverRuntime();
      try {
        await FilePicker.clearTemporaryFiles();
      } catch (_) {
        // Temporary-file cleanup is best-effort and does not change restore state.
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('النسخ الاحتياطي والاستعادة')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.lock_outline, size: 34),
                    const SizedBox(height: 12),
                    const Text(
                      'نسخة محلية مشفّرة',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'يجمع RHM قاعدة SQLite والملفات المحلية في حزمة واحدة، ويتحقق من البصمات ثم يشفر الحزمة باستخدام AES-256-GCM ومفتاح مشتق من كلمة المرور. لا تُضمّن مفاتيح مزوّدي الذكاء الاصطناعي؛ فهي محفوظة منفصلة في Android Secure Storage.',
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _passphrase,
                      obscureText: _obscurePassphrase,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: 'كلمة مرور النسخة',
                        helperText: '12 حرفاً على الأقل. استخدم عبارة قوية وفريدة.',
                        suffixIcon: IconButton(
                          tooltip: _obscurePassphrase ? 'إظهار كلمة المرور' : 'إخفاء كلمة المرور',
                          onPressed: () => setState(
                            () => _obscurePassphrase = !_obscurePassphrase,
                          ),
                          icon: Icon(
                            _obscurePassphrase
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _confirmation,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: 'تأكيد كلمة المرور',
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _busy ? null : _exportBackup,
                      icon: const Icon(Icons.download_outlined),
                      label: const Text('إنشاء نسخة احتياطية'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _restoreBackup,
                      icon: const Icon(Icons.restore),
                      label: const Text('استعادة ملف .rhmbak'),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'قبل الاستعادة: سيستبدل RHM قاعدة SQLite وجميع الملفات المحلية الموجودة في النسخة المختارة. لن تبقى تغييرات أو ملفات RHM أُضيفت بعد إنشاء النسخة. مفاتيح مزوّدي الذكاء الاصطناعي غير مشمولة ولن تتغير.',
                      style: TextStyle(height: 1.4),
                    ),
                    if (_busy) ...[
                      const SizedBox(height: 18),
                      const LinearProgressIndicator(),
                    ],
                    if (_status != null) ...[
                      const SizedBox(height: 14),
                      Text(_status!, style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        height: 1.5,
                      )),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(_error!, style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        height: 1.5,
                      )),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('أين تُحفظ النسخة؟'),
              subtitle: Text(
                'على Android 10 والإصدارات الأحدث تُحفظ في Downloads/RHM. على الإصدارات الأقدم تُحفظ في مجلد Documents الخاص بالتطبيق.',
              ),
            ),
            const ListTile(
              leading: Icon(Icons.warning_amber_outlined),
              title: Text('احفظ كلمة المرور'),
              subtitle: Text(
                'لا يحتفظ التطبيق بكلمة المرور. فقدانها يعني تعذّر فك تشفير النسخة. لا يمكن استخدام نسخة احتياطية تالفة أو ذات إصدار مخطط غير مدعوم.',
              ),
            ),
          ],
        ),
      );
}
