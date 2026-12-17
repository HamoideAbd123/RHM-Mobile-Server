import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api_client.dart';
import '../workspace_shared.dart';

const _fileExtensions = <String>[
  'pdf',
  'txt',
  'md',
  'csv',
  'json',
  'png',
  'jpg',
  'jpeg',
  'webp',
];

String? _mediaTypeForName(String name) {
  final extension = name.split('.').last.toLowerCase();
  return switch (extension) {
    'pdf' => 'application/pdf',
    'txt' || 'md' || 'csv' || 'json' => 'text/plain',
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    _ => null,
  };
}

class RhmFilesScreen extends StatefulWidget {
  const RhmFilesScreen({super.key, required this.api});
  final RhmApiClient api;

  @override
  State<RhmFilesScreen> createState() => _RhmFilesScreenState();
}

class _RhmFilesScreenState extends State<RhmFilesScreen> {
  List<Map<String, dynamic>> _files = [];
  List<RhmProject> _projects = [];
  String? _projectId;
  bool _loading = true;
  bool _uploading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait<Object>([
        widget.api.listLocalFiles(projectId: _projectId),
        widget.api.listProjects(),
      ]);
      if (!mounted) return;
      setState(() {
        _files = results[0] as List<Map<String, dynamic>>;
        _projects = results[1] as List<RhmProject>;
      });
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _upload() async {
    if (_uploading) return;
    FilePickerResult? selection;
    try {
      selection = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: _fileExtensions,
        allowMultiple: false,
        withData: true,
      );
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
      return;
    }
    if (selection == null || selection.files.isEmpty || !mounted) return;

    final selected = selection.files.single;
    final mediaType = _mediaTypeForName(selected.name);
    final bytes = selected.bytes;
    if (mediaType == null || bytes == null || bytes.isEmpty) {
      setState(() => _error = 'تعذر قراءة الملف أو نوعه غير مدعوم.');
      return;
    }
    if (bytes.length > 10 * 1024 * 1024) {
      setState(() => _error = 'الحد الأقصى لحجم الملف 10 MiB.');
      return;
    }

    setState(() {
      _uploading = true;
      _error = null;
    });
    try {
      final uploaded = await widget.api.uploadLocalFile(
        name: selected.name,
        mediaType: mediaType,
        bytes: bytes,
        projectId: _projectId,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم حفظ الملف ${uploaded['name']} محلياً.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      try {
        await FilePicker.platform.clearTemporaryFiles();
      } catch (_) {
        // Picker cleanup is best-effort; it does not change upload state.
      }
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _openFile(Map<String, dynamic> file) async {
    final id = file['file_id'] as String?;
    final name = file['name']?.toString() ?? 'RHM file';
    final mediaType = file['media_type']?.toString() ?? '';
    if (id == null) return;
    try {
      final bytes = await widget.api.downloadLocalFile(id);
      if (!mounted) return;
      if (mediaType == 'text/plain') {
        final decoded = utf8.decode(bytes, allowMalformed: false);
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => RhmTextFilePreviewScreen(
              name: name,
              content: decoded,
            ),
          ),
        );
      } else if (mediaType.startsWith('image/')) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => RhmImageFilePreviewScreen(
              name: name,
              bytes: bytes,
            ),
          ),
        );
      } else if (mediaType == 'application/pdf') {
        final directory = await getTemporaryDirectory();
        final extension = name.toLowerCase().endsWith('.pdf') ? '.pdf' : '.bin';
        final filePath = '${directory.path}/rhm-preview-${id.replaceAll('-', '')}$extension';
        final localCopy = File(filePath);
        await localCopy.writeAsBytes(bytes, flush: true);
        final result = await OpenFilex.open(localCopy.path);
        if (!mounted) return;
        if (result.type != ResultType.done) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('تعذر فتح عارض PDF: ${result.message}')),
          );
        }
      }
    } on FormatException {
      if (mounted) setState(() => _error = 'محتوى الملف النصي ليس UTF-8 صالحاً.');
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    }
  }

  Future<void> _deleteFile(Map<String, dynamic> file) async {
    final id = file['file_id'] as String?;
    if (id == null) return;
    final name = file['name']?.toString() ?? 'الملف';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف الملف'),
        content: Text('سيُحذف الملف «$name» من التخزين المحلي. لا يمكن التراجع عن ذلك.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف الملف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.deleteLocalFile(id, confirm: true);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    }
  }

  String _sizeLabel(Object? value) {
    final bytes = value is int ? value : int.tryParse(value?.toString() ?? '') ?? 0;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MiB';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('الملفات المحلية'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              onPressed: _loading || _uploading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: 'رفع ملف',
              onPressed: _uploading ? null : _upload,
              icon: const Icon(Icons.upload_file),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _uploading ? null : _upload,
          icon: const Icon(Icons.add),
          label: const Text('رفع ملف'),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: DropdownButtonFormField<String?>(
                initialValue: _projectId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'تصفية حسب المشروع',
                  prefixIcon: Icon(Icons.folder_outlined),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('كل الملفات'),
                  ),
                  ..._projects.map((project) => DropdownMenuItem<String?>(
                        value: project.id,
                        child: Text(project.name, overflow: TextOverflow.ellipsis),
                      )),
                ],
                onChanged: (value) {
                  setState(() => _projectId = value);
                  _load();
                },
              ),
            ),
            if (_uploading) const LinearProgressIndicator(),
            if (_error != null)
              Material(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(_error!),
                ),
              ),
            Expanded(
              child: _loading
                  ? workspaceLoadingWidget()
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: _files.isEmpty
                          ? ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: [
                                workspaceEmpty(
                                  context,
                                  'لا توجد ملفات محفوظة',
                                  'ارفع PDF أو صورة أو ملفاً نصياً لحفظه داخل مساحة RHM الخاصة.',
                                  Icons.folder_open_outlined,
                                ),
                              ],
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
                              physics: const AlwaysScrollableScrollPhysics(),
                              itemCount: _files.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 6),
                              itemBuilder: (context, index) {
                                final file = _files[index];
                                final type = file['media_type']?.toString() ?? '';
                                final icon = type == 'application/pdf'
                                    ? Icons.picture_as_pdf_outlined
                                    : type.startsWith('image/')
                                        ? Icons.image_outlined
                                        : Icons.description_outlined;
                                return Card(
                                  elevation: 0,
                                  child: ListTile(
                                    leading: Icon(icon),
                                    title: Text(
                                      file['name']?.toString() ?? 'ملف',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text(
                                      '${_sizeLabel(file['size_bytes'])} · $type',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    onTap: () => _openFile(file),
                                    trailing: IconButton(
                                      tooltip: 'حذف',
                                      onPressed: () => _deleteFile(file),
                                      icon: const Icon(Icons.delete_outline),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
            ),
          ],
        ),
      );
}

class RhmTextFilePreviewScreen extends StatelessWidget {
  const RhmTextFilePreviewScreen({
    super.key,
    required this.name,
    required this.content,
  });
  final String name;
  final String content;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(name)),
        body: SelectionArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Text(content, textDirection: TextDirection.ltr),
          ),
        ),
      );
}

class RhmImageFilePreviewScreen extends StatelessWidget {
  const RhmImageFilePreviewScreen({
    super.key,
    required this.name,
    required this.bytes,
  });
  final String name;
  final List<int> bytes;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(name)),
        body: Center(
          child: InteractiveViewer(
            child: Image.memory(
              bytes is List<int> ? Uint8List.fromList(bytes) : bytes,
              errorBuilder: (_, __, ___) => const Text('تعذر عرض الصورة.'),
            ),
          ),
        ),
      );
}
