import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../rhm_theme.dart';
import '../workspace_shared.dart';

class RhmActivityScreen extends StatefulWidget {
  const RhmActivityScreen({super.key, required this.api});
  final RhmApiClient api;

  @override
  State<RhmActivityScreen> createState() => _RhmActivityScreenState();
}

class _RhmActivityScreenState extends State<RhmActivityScreen> {
  static const _pageSize = 50;
  final _scrollController = ScrollController();
  final List<RhmAuditEvent> _events = [];
  String? _eventType;
  String? _entityType;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (_loadingMore || (!reset && !_hasMore)) return;
    if (reset) {
      setState(() {
        _loading = true;
        _hasMore = true;
        _error = null;
      });
    } else {
      setState(() {
        _loadingMore = true;
        _error = null;
      });
    }

    try {
      final page = await widget.api.listActivityEvents(
        limit: _pageSize,
        offset: reset ? 0 : _events.length,
        eventType: _eventType,
        entityType: _entityType,
      );
      if (!mounted) return;
      setState(() {
        if (reset) _events.clear();
        _events.addAll(page);
        _hasMore = page.length == _pageSize;
      });
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  String _eventLabel(String value) => switch (value) {
        'project' => 'المشاريع',
        'task' => 'المهام',
        'memory' => 'الذاكرة',
        'conversation' => 'المحادثات',
        'agent' => 'الوكلاء',
        'file' => 'الملفات',
        'tool' => 'الأدوات',
        _ => value,
      };

  String _entityLabel(String? value) => switch (value) {
        'project' => 'مشروع',
        'task' => 'مهمة',
        'memory' => 'ذاكرة',
        'conversation' => 'محادثة',
        'agent_run' => 'تشغيل وكيل',
        'file' => 'ملف',
        _ => value ?? 'عام',
      };

  String _actionLabel(String value) => switch (value) {
        'project.updated' => 'تحديث مشروع',
        'task.updated' => 'تحديث مهمة',
        'task.deleted' => 'حذف مهمة',
        'memory.created' => 'إضافة ذاكرة',
        'memory.updated' => 'تعديل ذاكرة',
        'memory.deleted' => 'حذف ذاكرة',
        'conversation.created' => 'إنشاء محادثة',
        'conversation.renamed' => 'إعادة تسمية محادثة',
        'conversation.deleted' => 'حذف محادثة',
        _ => value,
      };

  String _date(DateTime? value) {
    if (value == null) return 'وقت غير متاح';
    final local = value.toLocal();
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}  '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  String _changedFields(RhmAuditEvent event) {
    final fields = event.payload['changed_fields'];
    if (fields is! List || fields.isEmpty) return '';
    const labels = <String, String>{
      'name': 'الاسم',
      'description': 'الوصف',
      'status': 'الحالة',
      'priority': 'الأولوية',
      'title': 'العنوان',
    };
    final values = fields.whereType<String>().map((field) => labels[field] ?? field);
    return 'الحقول: ${values.join('، ')}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('النشاط'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              onPressed: _loading || _loadingMore ? null : () => _load(reset: true),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _eventType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'نوع النشاط',
                        prefixIcon: Icon(Icons.filter_list),
                      ),
                      items: const [
                        DropdownMenuItem<String?>(value: null, child: Text('الكل')),
                        DropdownMenuItem(value: 'project', child: Text('المشاريع')),
                        DropdownMenuItem(value: 'task', child: Text('المهام')),
                        DropdownMenuItem(value: 'memory', child: Text('الذاكرة')),
                        DropdownMenuItem(value: 'conversation', child: Text('المحادثات')),
                        DropdownMenuItem(value: 'file', child: Text('الملفات')),
                      ],
                      onChanged: (value) {
                        setState(() => _eventType = value);
                        _load(reset: true);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _entityType,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'الكيان'),
                      items: const [
                        DropdownMenuItem<String?>(value: null, child: Text('الكل')),
                        DropdownMenuItem(value: 'project', child: Text('مشروع')),
                        DropdownMenuItem(value: 'task', child: Text('مهمة')),
                        DropdownMenuItem(value: 'memory', child: Text('ذاكرة')),
                        DropdownMenuItem(value: 'conversation', child: Text('محادثة')),
                        DropdownMenuItem(value: 'file', child: Text('ملف')),
                      ],
                      onChanged: (value) {
                        setState(() => _entityType = value);
                        _load(reset: true);
                      },
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? workspaceLoadingWidget()
                  : RefreshIndicator(
                      onRefresh: () => _load(reset: true),
                      child: _events.isEmpty
                          ? ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: [
                                workspaceEmpty(
                                  context,
                                  'لا توجد أحداث بعد',
                                  'ستظهر هنا تغييرات المشاريع والمهام والذاكرة والمحادثات.',
                                  Icons.history,
                                ),
                              ],
                            )
                          : ListView.separated(
                              controller: _scrollController,
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
                              itemCount: _events.length + (_hasMore ? 1 : 0),
                              separatorBuilder: (_, __) => const SizedBox(height: 7),
                              itemBuilder: (context, index) {
                                if (index == _events.length) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    child: Center(
                                      child: _loadingMore
                                          ? const CircularProgressIndicator()
                                          : OutlinedButton.icon(
                                              onPressed: () => _load(),
                                              icon: const Icon(Icons.expand_more),
                                              label: const Text('تحميل المزيد'),
                                            ),
                                    ),
                                  );
                                }
                                final event = _events[index];
                                final changed = _changedFields(event);
                                return Card(
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15),
                                    side: BorderSide(
                                      color: Theme.of(context)
                                          .extension<RhmUiTokens>()!
                                          .border,
                                    ),
                                  ),
                                  child: ListTile(
                                    leading: CircleAvatar(
                                      backgroundColor: Theme.of(context)
                                          .extension<RhmUiTokens>()!
                                          .accentSoft,
                                      child: Icon(
                                        Icons.history,
                                        color: Theme.of(context).colorScheme.primary,
                                      ),
                                    ),
                                    title: Text(
                                      _actionLabel(event.action),
                                      style: const TextStyle(fontWeight: FontWeight.w700),
                                    ),
                                    subtitle: Text(
                                      '${_eventLabel(event.eventType)} · '
                                      '${_entityLabel(event.entityType)} · '
                                      '${event.actor}\n'
                                      '${_date(event.createdAt)}'
                                      '${changed.isEmpty ? '' : '\n$changed'}',
                                      maxLines: 4,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    isThreeLine: changed.isNotEmpty,
                                  ),
                                );
                              },
                            ),
                    ),
            ),
          ],
        ),
        bottomSheet: _error == null
            ? null
            : Material(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(_error!),
                ),
              ),
      );
}
