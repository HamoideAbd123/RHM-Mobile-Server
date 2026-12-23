import 'package:material_ui/material_ui.dart';
import '../api_client.dart';
import '../rhm_theme.dart';
import '../workspace_shared.dart';

class RhmTasksScreen extends StatefulWidget {
  const RhmTasksScreen({super.key, required this.api});
  final RhmApiClient api;
  @override
  State<RhmTasksScreen> createState() => _RhmTasksScreenState();
}

class _RhmTasksScreenState extends State<RhmTasksScreen> {
  List<RhmTask> _items = [];
  List<RhmProject> _projects = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _mutating = false;
  bool _hasMore = false;
  String? _nextBefore;
  String? _error;
  String? _filterProjectName;
  int _loadEpoch = 0;
  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    final requestEpoch = ++_loadEpoch;
    setState(() {
      _loading = true;
      _loadingMore = false;
      // Preserve the previous cursor during a refresh so it can be retried
      // when the refresh request fails.
      _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        widget.api.listTasksPage(projectName: _filterProjectName),
        widget.api.listProjects(limit: 100),
      ]);
      if (mounted && _loadEpoch == requestEpoch) {
        final page = results[0] as RhmTaskPage;
        setState(() {
          _items = page.items;
          _hasMore = page.hasMore;
          _nextBefore = page.nextBefore;
          _projects = results[1] as List<RhmProject>;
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
      final page = await widget.api.listTasksPage(
        projectName: _filterProjectName,
        before: cursor,
      );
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
    if (_mutating) return;
    setState(() => _mutating = true);
    final title = TextEditingController();
    final description = TextEditingController();
    String? projectName;
    String priority = 'normal';
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (ctx, update) => AlertDialog(
          title: const Text('إنشاء مهمة'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: title, autofocus: true, decoration: const InputDecoration(labelText: 'عنوان المهمة')),
            const SizedBox(height: 8),
            TextField(controller: description, maxLines: 2, decoration: const InputDecoration(labelText: 'الوصف')),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: projectName,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'المشروع'),
              items: [const DropdownMenuItem<String>(value: null, child: Text('مهمة عامة')), ..._projects.map((p) => DropdownMenuItem(value: p.name, child: Text(p.name)))],
              onChanged: (v) => update(() => projectName = v),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: priority,
              decoration: const InputDecoration(labelText: 'الأولوية'),
              items: const [
                DropdownMenuItem(value: 'low', child: Text('منخفضة')),
                DropdownMenuItem(value: 'normal', child: Text('عادية')),
                DropdownMenuItem(value: 'high', child: Text('عالية')),
                DropdownMenuItem(value: 'urgent', child: Text('عاجلة')),
              ],
              onChanged: (v) => update(() => priority = v ?? 'normal'),
            ),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إنشاء')),
          ],
        )),
      );
      if (!mounted || ok != true || title.text.trim().isEmpty) return;
      await widget.api.createTask(
        title.text.trim(),
        projectName: projectName,
        description: description.text.trim().isEmpty ? null : description.text.trim(),
        priority: priority,
      );
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = workspaceErrorText(e));
    } finally {
      title.dispose();
      description.dispose();
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _status(RhmTask task, String status) async {
    if (_mutating) return;
    setState(() => _mutating = true);
    try {
      final updated = await widget.api.updateTask(task.id, status: status);
      if (mounted) setState(() => _items = _items.map((x) => x.id == task.id ? updated : x).toList());
    } catch (e) { if (mounted) setState(() => _error = workspaceErrorText(e)); }
    finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _edit(RhmTask task) async {
    if (_mutating) return;
    setState(() => _mutating = true);
    final title = TextEditingController(text: task.title);
    final description = TextEditingController(text: task.description ?? '');
    var priority = task.priority;
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, updateDialog) => AlertDialog(
            title: const Text('تعديل المهمة'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: title,
                    autofocus: true,
                    maxLength: 300,
                    decoration: const InputDecoration(labelText: 'عنوان المهمة'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: description,
                    maxLines: 3,
                    maxLength: 10000,
                    decoration: const InputDecoration(labelText: 'الوصف'),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: priority,
                    decoration: const InputDecoration(labelText: 'الأولوية'),
                    items: const [
                      DropdownMenuItem(value: 'low', child: Text('منخفضة')),
                      DropdownMenuItem(value: 'normal', child: Text('عادية')),
                      DropdownMenuItem(value: 'high', child: Text('عالية')),
                      DropdownMenuItem(value: 'urgent', child: Text('عاجلة')),
                    ],
                    onChanged: (value) => updateDialog(
                      () => priority = value ?? 'normal',
                    ),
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
                  if (title.text.trim().isEmpty) return;
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || accepted != true || title.text.trim().isEmpty) return;
      final updated = await widget.api.updateTask(
        task.id,
        title: title.text.trim(),
        priority: priority,
        description: description.text.trim().isEmpty
            ? null
            : description.text.trim(),
        clearDescription: description.text.trim().isEmpty,
      );
      if (mounted) {
        setState(() {
          _items = _items.map((item) => item.id == task.id ? updated : item).toList();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ تعديلات المهمة.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      title.dispose();
      description.dispose();
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _delete(RhmTask task) async {
    if (_mutating) return;
    setState(() => _mutating = true);
    try {
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('حذف المهمة'),
          content: Text('هل تريد حذف المهمة «${task.title}»؟ لا يمكن التراجع عن هذا الإجراء.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('حذف'),
            ),
          ],
        ),
      );
      if (!mounted || approved != true) return;
      await widget.api.deleteTask(task.id);
      if (!mounted) return;
      setState(() => _items.removeWhere((item) => item.id == task.id));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حذف المهمة.')),
      );
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  String _label(String v) => switch (v) {
    'done' => 'مكتملة',
    'in_progress' => 'قيد التنفيذ',
    'cancelled' => 'ملغاة',
    _ => 'مفتوحة',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('المهام'), actions: [
      IconButton(onPressed: _mutating ? null : _create, tooltip: 'مهمة جديدة', icon: const Icon(Icons.add)),
      IconButton(onPressed: _load, tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
    ]),
    body: _loading ? workspaceLoadingWidget() : Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: DropdownButtonFormField<String>(
            initialValue: _filterProjectName,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'تصفية المهام حسب المشروع',
              prefixIcon: Icon(Icons.filter_list),
            ),
            items: [
              const DropdownMenuItem<String>(value: null, child: Text('كل المهام')),
              ..._projects.map((project) => DropdownMenuItem<String>(
                value: project.name,
                child: Text(project.name, overflow: TextOverflow.ellipsis),
              )),
            ],
            onChanged: (value) {
              setState(() {
                _filterProjectName = value;
                // Never display records from the previous project under a
                // newly selected filter, including when the new request fails.
                _items = [];
                _hasMore = false;
                _nextBefore = null;
                _error = null;
              });
              _load();
            },
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: _items.isEmpty
              ? ListView(children: [workspaceEmpty(context, 'لا توجد مهام', 'أنشئ مهمة واربطها بمشروع أو اتركها مهمة عامة.', Icons.task_alt)])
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
                  label: Text(_loadingMore ? 'جارٍ تحميل المزيد…' : 'تحميل المزيد من المهام'),
                ),
              );
            }
            final task = _items[i];
            return Card(elevation: 0, child: ListTile(
              title: Text(task.title, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('${_label(task.status)} · أولوية ${task.priority}${task.description?.isNotEmpty == true ? '\n${task.description}' : ''}'),
              trailing: PopupMenuButton<String>(
                tooltip: 'إجراءات المهمة',
                onSelected: (value) {
                  if (value == 'edit') {
                    _edit(task);
                  } else if (value == 'delete') {
                    _delete(task);
                  } else {
                    _status(task, value);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'open', child: Text('مفتوحة')),
                  const PopupMenuItem(value: 'in_progress', child: Text('قيد التنفيذ')),
                  const PopupMenuItem(value: 'done', child: Text('مكتملة')),
                  const PopupMenuItem(value: 'cancelled', child: Text('ملغاة')),
                  const PopupMenuDivider(),
                  const PopupMenuItem(
                    value: 'edit',
                    child: ListTile(
                      leading: Icon(Icons.edit_outlined),
                      title: Text('تعديل المهمة'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      leading: Icon(Icons.delete_outline),
                      title: Text('حذف المهمة'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
                child: Chip(label: Text(_label(task.status)), side: BorderSide.none, backgroundColor: Theme.of(context).extension<RhmUiTokens>()!.accentSoft),
              ),
            ));
          },
          ),
        ),
        ),
      ],
    ),
    bottomSheet: _error == null ? null : Material(color: Theme.of(context).colorScheme.errorContainer, child: Padding(padding: const EdgeInsets.all(10), child: Text(_error!))),
  );
}
