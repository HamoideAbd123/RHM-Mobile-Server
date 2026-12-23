import 'package:material_ui/material_ui.dart';
import '../api_client.dart';
import '../rhm_theme.dart';
import '../workspace_shared.dart';

class RhmProjectsScreen extends StatefulWidget {
  const RhmProjectsScreen({super.key, required this.api});
  final RhmApiClient api;
  @override
  State<RhmProjectsScreen> createState() => _RhmProjectsScreenState();
}

class _RhmProjectsScreenState extends State<RhmProjectsScreen> {
  List<RhmProject> _items = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _creating = false;
  bool _hasMore = false;
  String? _nextBefore;
  String? _error;
  int _loadEpoch = 0;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    final requestEpoch = ++_loadEpoch;
    setState(() {
      _loading = true;
      _loadingMore = false;
      // Keep the current cursor while refreshing. If the refresh fails,
      // the visible previous page must remain pageable.
      _error = null;
    });
    try {
      final page = await widget.api.listProjectsPage();
      if (mounted && _loadEpoch == requestEpoch) {
        setState(() {
          _items = page.items;
          _hasMore = page.hasMore;
          _nextBefore = page.nextBefore;
        });
      }
    } catch (e) {
      if (mounted && _loadEpoch == requestEpoch) {
        setState(() => _error = workspaceErrorText(e));
      }
    } finally {
      if (mounted && _loadEpoch == requestEpoch) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadMore() async {
    final cursor = _nextBefore;
    if (_loading || _loadingMore || !_hasMore || cursor == null) return;
    final requestEpoch = _loadEpoch;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final page = await widget.api.listProjectsPage(before: cursor);
      if (!mounted || _loadEpoch != requestEpoch) return;
      final existingIds = _items.map((item) => item.id).toSet();
      setState(() {
        _items.addAll(page.items.where((item) => existingIds.add(item.id)));
        _hasMore = page.hasMore;
        _nextBefore = page.nextBefore;
      });
    } catch (e) {
      if (mounted && _loadEpoch == requestEpoch) {
        setState(() => _error = workspaceErrorText(e));
      }
    } finally {
      if (mounted && _loadEpoch == requestEpoch) {
        setState(() => _loadingMore = false);
      }
    }
  }

  Future<void> _create() async {
    if (_creating) return;
    final name = TextEditingController();
    final description = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إنشاء مشروع'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'اسم المشروع')),
          const SizedBox(height: 8),
          TextField(controller: description, maxLines: 2, decoration: const InputDecoration(labelText: 'الوصف (اختياري)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) { name.dispose(); description.dispose(); return; }
    if (!mounted) { name.dispose(); description.dispose(); return; }
    setState(() => _creating = true);
    try {
      await widget.api.createProject(name.text.trim(), description: description.text.trim().isEmpty ? null : description.text.trim());
      await _load();
    } catch (e) { if (mounted) setState(() => _error = workspaceErrorText(e)); }
    finally {
      name.dispose();
      description.dispose();
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('المشاريع'), actions: [
      IconButton(onPressed: _creating ? null : _create, tooltip: 'مشروع جديد', icon: const Icon(Icons.add)),
      IconButton(onPressed: _load, tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
    ]),
    body: _loading ? workspaceLoadingWidget() : RefreshIndicator(
      onRefresh: _load,
      child: _items.isEmpty
        ? ListView(children: [workspaceEmpty(context, 'لا توجد مشاريع بعد', 'أنشئ مشروعًا لتنظيم العمل والمهام والذاكرة.', Icons.folder_open_outlined)])
        : ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: _items.length + (_hasMore ? 1 : 0),
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (ctx, i) {
              if (i == _items.length) {
                return Center(
                  child: TextButton.icon(
                    onPressed: _loadingMore ? null : _loadMore,
                    icon: _loadingMore
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.expand_more),
                    label: Text(_loadingMore ? 'جارٍ تحميل المزيد…' : 'تحميل المزيد من المشاريع'),
                  ),
                );
              }
              final p = _items[i];
              return Card(elevation: 0, child: ListTile(
                leading: CircleAvatar(backgroundColor: Theme.of(ctx).extension<RhmUiTokens>()!.accentSoft, child: Icon(Icons.folder_outlined, color: Theme.of(ctx).colorScheme.primary)),
                title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(p.description?.isNotEmpty == true ? p.description! : 'الحالة: ${p.status}'),
                onTap: () async {
                  await Navigator.push(
                    ctx,
                    MaterialPageRoute(
                      builder: (_) => RhmProjectDetailsScreen(api: widget.api, project: p),
                    ),
                  );
                  if (mounted) _load();
                },
              ));
            },
          ),
    ),
    bottomSheet: _error == null ? null : Material(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(padding: const EdgeInsets.all(10), child: Text(_error!)),
    ),
  );
}

class RhmProjectDetailsScreen extends StatefulWidget {
  const RhmProjectDetailsScreen({super.key, required this.api, required this.project});
  final RhmApiClient api;
  final RhmProject project;
  @override
  State<RhmProjectDetailsScreen> createState() => _RhmProjectDetailsScreenState();
}

class _RhmProjectDetailsScreenState extends State<RhmProjectDetailsScreen> {
  Map<String, dynamic>? _data;
  late RhmProject _project;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _project = widget.project;
    _load();
  }
  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final result = await widget.api.getProjectContext(_project.name);
      if (mounted) setState(() => _data = result);
    } catch (e) { if (mounted) setState(() => _error = workspaceErrorText(e)); }
    finally { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _editProject() async {
    final name = TextEditingController(text: _project.name);
    final description = TextEditingController(text: _project.description ?? '');
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تعديل المشروع'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                maxLength: 200,
                decoration: const InputDecoration(labelText: 'اسم المشروع'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: description,
                maxLines: 3,
                maxLength: 10000,
                decoration: const InputDecoration(labelText: 'الوصف'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              if (name.text.trim().isEmpty) return;
              Navigator.pop(dialogContext, true);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (!mounted) {
      name.dispose();
      description.dispose();
      return;
    }
    if (accepted != true || name.text.trim().isEmpty) {
      name.dispose();
      description.dispose();
      return;
    }

    setState(() => _saving = true);
    try {
      final updated = await widget.api.updateProject(
        _project.id,
        name: name.text.trim(),
        description: description.text.trim().isEmpty
            ? null
            : description.text.trim(),
        clearDescription: description.text.trim().isEmpty,
      );
      if (!mounted) return;
      setState(() => _project = updated);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ تعديلات المشروع.')),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = workspaceErrorText(error));
      }
    } finally {
      name.dispose();
      description.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setArchived(bool archived) async {
    if (_saving) return;
    if (archived) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('أرشفة المشروع'),
          content: const Text(
            'سيظل المشروع وبياناته محفوظة، لكنه سيظهر كأرشيف. يمكنك إعادته إلى المشاريع النشطة لاحقاً.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('أرشفة'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
    }

    setState(() => _saving = true);
    try {
      final updated = await widget.api.updateProject(
        _project.id,
        status: archived ? 'archived' : 'active',
      );
      if (!mounted) return;
      setState(() => _project = updated);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(archived ? 'تمت أرشفة المشروع.' : 'تمت إعادة تنشيط المشروع.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
  @override
  Widget build(BuildContext context) {
    final tasks = _data?['open_tasks'] as List? ?? const [];
    final memories = _data?['memories'] as List? ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: Text(_project.name),
        actions: [
          PopupMenuButton<String>(
            enabled: !_saving,
            tooltip: 'إجراءات المشروع',
            onSelected: (action) {
              if (action == 'edit') _editProject();
              if (action == 'archive') _setArchived(true);
              if (action == 'activate') _setArchived(false);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'edit',
                child: ListTile(
                  leading: Icon(Icons.edit_outlined),
                  title: Text('تعديل المشروع'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              if (_project.status == 'archived')
                const PopupMenuItem(
                  value: 'activate',
                  child: ListTile(
                    leading: Icon(Icons.unarchive_outlined),
                    title: Text('إعادة تنشيط'),
                    contentPadding: EdgeInsets.zero,
                  ),
                )
              else
                const PopupMenuItem(
                  value: 'archive',
                  child: ListTile(
                    leading: Icon(Icons.archive_outlined),
                    title: Text('أرشفة المشروع'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
            ],
          ),
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading ? workspaceLoadingWidget() : _error != null ? workspaceEmpty(context, 'تعذر تحميل السياق', _error!, Icons.error_outline) : RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Row(
            children: [
              Chip(
                label: Text(_project.status == 'archived' ? 'مؤرشف' : 'نشط'),
              ),
              const SizedBox(width: 8),
              if (_saving)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _project.description ?? 'سياق المشروع في RHM',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          _detailCard('المهام المفتوحة', tasks, (x) => '${x['title'] ?? 'مهمة'} · ${x['status'] ?? 'open'}', Icons.checklist),
          const SizedBox(height: 12),
          _detailCard('الذكريات المرتبطة', memories, (x) => x['content']?.toString() ?? '', Icons.psychology_outlined),
        ]),
      ),
    );
  }

  Widget _detailCard(String title, List values, String Function(dynamic) label, IconData icon) => Card(
    elevation: 0,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        const Divider(),
        if (values.isEmpty) Text('لا توجد عناصر مرتبطة.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ...values.map((v) => ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(icon, color: Theme.of(context).colorScheme.primary), title: Text(label(v)))),
      ]),
    ),
  );
}
