import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../workspace_shared.dart';

class RhmAgentsScreen extends StatefulWidget {
  const RhmAgentsScreen({super.key, required this.api});
  final RhmApiClient api;

  @override
  State<RhmAgentsScreen> createState() => _RhmAgentsScreenState();
}

class _RhmAgentsScreenState extends State<RhmAgentsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _runTitle = TextEditingController();
  final _runPrompt = TextEditingController();

  List<Map<String, dynamic>> _profiles = [];
  List<RhmProject> _projects = [];
  List<Map<String, dynamic>> _runs = [];
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _approvals = [];
  String? _selectedAgentId;
  String? _selectedProjectId;
  String? _error;
  bool _loading = true;
  bool _busy = false;
  final Set<String> _executingRunIds = {};

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _runTitle.dispose();
    _runPrompt.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        widget.api.listAgentProfiles(),
        widget.api.listProjects(),
        widget.api.listAgentRuns(),
        widget.api.listAgentApprovals(),
        widget.api.listAgentPlans(),
      ]);
      if (!mounted) return;
      final profiles = results[0] as List<Map<String, dynamic>>;
      final projects = results[1] as List<RhmProject>;
      setState(() {
        _profiles = profiles;
        _projects = projects;
        _runs = results[2] as List<Map<String, dynamic>>;
        _approvals = results[3] as List<Map<String, dynamic>>;
        _plans = results[4] as List<Map<String, dynamic>>;
        if (!_profiles.any((item) => item['agent_id'] == _selectedAgentId)) {
          _selectedAgentId = _profiles.isEmpty
              ? null
              : _profiles.first['agent_id'] as String?;
        }
        if (!_projects.any((item) => item.id == _selectedProjectId)) {
          _selectedProjectId = _projects.isEmpty ? null : _projects.first.id;
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createProfile() async {
    final name = TextEditingController();
    final role = TextEditingController(text: 'project_planner');
    final instructions = TextEditingController(
      text: 'Analyze the selected project context and prepare a plan. '
          'Do not execute external actions.',
    );
    final description = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('إنشاء ملف وكيل'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'اسم الوكيل'),
              ),
              TextField(
                controller: role,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'الدور'),
              ),
              TextField(
                controller: description,
                maxLength: 2000,
                decoration: const InputDecoration(labelText: 'الوصف'),
              ),
              TextField(
                controller: instructions,
                minLines: 3,
                maxLines: 6,
                maxLength: 12000,
                decoration: const InputDecoration(
                  labelText: 'تعليمات الوكيل',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'يمكن للوكيل قراءة سياق المشروع فقط بعد منحه صلاحية صريحة. '
                'مرحلة التنفيذ الحالية لا تسمح بالكتابة أو MCP أو shell أو الأدوات الخارجية.',
                style: TextStyle(fontSize: 12),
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
              if (name.text.trim().isEmpty ||
                  role.text.trim().isEmpty ||
                  instructions.text.trim().length < 12) {
                return;
              }
              Navigator.pop(dialogContext, true);
            },
            child: const Text('إنشاء'),
          ),
        ],
      ),
    );
    if (!mounted || result != true) {
      name.dispose();
      role.dispose();
      instructions.dispose();
      description.dispose();
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await widget.api.createAgentProfile(
        name: name.text.trim(),
        role: role.text.trim(),
        instructions: instructions.text.trim(),
        description: description.text.trim(),
        capabilities: const ['project.read'],
        allowedTools: const ['project.context'],
      );
      _selectedAgentId = created['agent_id'] as String;
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      name.dispose();
      role.dispose();
      instructions.dispose();
      description.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleProfile(Map<String, dynamic> profile) async {
    final id = profile['agent_id'] as String?;
    if (id == null) return;
    final enabled = profile['enabled'] != true;
    try {
      await widget.api.setAgentEnabled(id, enabled: enabled);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    }
  }

  Future<void> _grantReadOnlyProject(Map<String, dynamic> profile) async {
    final projectId = _selectedProjectId;
    final agentId = profile['agent_id'] as String?;
    if (projectId == null || agentId == null) {
      setState(() => _error = 'أنشئ مشروعاً واختره أولاً.');
      return;
    }
    String projectName = projectId;
    for (final item in _projects) {
      if (item.id == projectId) {
        projectName = item.name;
        break;
      }
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('منح صلاحية قراءة مشروع'),
        content: Text(
          'سيُسمح للوكيل «${profile['name']}» بطلب صلاحية قراءة «$projectName». '
          'هذا لا ينفّذ أدوات أو إجراءات خارجية.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تأكيد المنح'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    try {
      await widget.api.grantAgentProject(
        agentId,
        projectId,
        capabilities: const ['project.read'],
        allowedTools: const ['read_project'],
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تسجيل صلاحية القراءة للمشروع.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    }
  }

  Future<void> _createMultiAgentPlan() async {
    final projectId = _selectedProjectId;
    if (projectId == null || _profiles.isEmpty) {
      setState(() => _error = 'اختر مشروعاً وأنشئ ملف وكيل واحداً على الأقل.');
      return;
    }
    final title = TextEditingController(text: 'خطة عمل متعددة الوكلاء');
    final taskDrafts = <Map<String, dynamic>>[
      {
        'taskId': TextEditingController(text: 'research'),
        'description': TextEditingController(),
        'dependsOn': TextEditingController(),
        'agentId': _selectedAgentId,
      },
      {
        'taskId': TextEditingController(text: 'review'),
        'description': TextEditingController(),
        'dependsOn': TextEditingController(text: 'research'),
        'agentId': _selectedAgentId,
      },
    ];
    void disposeDrafts() {
      title.dispose();
      for (final draft in taskDrafts) {
        (draft['taskId'] as TextEditingController).dispose();
        (draft['description'] as TextEditingController).dispose();
        (draft['dependsOn'] as TextEditingController).dispose();
      }
    }

    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, updateDialog) => AlertDialog(
          title: const Text('خطة متعددة الوكلاء'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: title,
                    maxLength: 200,
                    decoration: const InputDecoration(labelText: 'عنوان الخطة'),
                  ),
                  const SizedBox(height: 12),
                  for (var index = 0; index < taskDrafts.length; index++) ...[
                    Card(
                      elevation: 0,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'المهمة ${index + 1}',
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                ),
                                if (taskDrafts.length > 1)
                                  IconButton(
                                    tooltip: 'إزالة المهمة',
                                    onPressed: () => updateDialog(() {
                                      final removed = taskDrafts.removeAt(index);
                                      (removed['taskId'] as TextEditingController).dispose();
                                      (removed['description'] as TextEditingController).dispose();
                                      (removed['dependsOn'] as TextEditingController).dispose();
                                    }),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                              ],
                            ),
                            TextField(
                              controller: taskDrafts[index]['taskId'] as TextEditingController,
                              maxLength: 128,
                              decoration: const InputDecoration(labelText: 'معرّف المهمة'),
                            ),
                            DropdownButtonFormField<String>(
                              initialValue: taskDrafts[index]['agentId'] as String?,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'الوكيل المسؤول'),
                              items: _profiles.map((profile) => DropdownMenuItem<String>(
                                value: profile['agent_id'] as String?,
                                child: Text(profile['name']?.toString() ?? ''),
                              )).toList(),
                              onChanged: (value) => updateDialog(
                                () => taskDrafts[index]['agentId'] = value,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: taskDrafts[index]['description'] as TextEditingController,
                              minLines: 2,
                              maxLines: 4,
                              maxLength: 4000,
                              decoration: const InputDecoration(
                                labelText: 'وصف المهمة',
                                alignLabelWithHint: true,
                              ),
                            ),
                            TextField(
                              controller: taskDrafts[index]['dependsOn'] as TextEditingController,
                              decoration: const InputDecoration(
                                labelText: 'تعتمد على (معرّفات مفصولة بفواصل)',
                                helperText: 'اتركها فارغة إذا لم توجد تبعيات.',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  OutlinedButton.icon(
                    onPressed: taskDrafts.length >= 20
                        ? null
                        : () => updateDialog(() {
                              final index = taskDrafts.length + 1;
                              taskDrafts.add({
                                'taskId': TextEditingController(text: 'task-$index'),
                                'description': TextEditingController(),
                                'dependsOn': TextEditingController(),
                                'agentId': _selectedAgentId,
                              });
                            }),
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة مهمة'),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'سيتم التحقق من التبعيات والدورات وترخيص كل وكيل للمشروع قبل حفظ الخطة. لا يتم جدولة التنفيذ.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (title.text.trim().isEmpty ||
                    taskDrafts.isEmpty ||
                    taskDrafts.any((draft) =>
                        (draft['taskId'] as TextEditingController).text.trim().isEmpty ||
                        (draft['description'] as TextEditingController).text.trim().isEmpty ||
                        draft['agentId'] == null)) {
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('التحقق وحفظ الخطة'),
            ),
          ],
        ),
      ),
    );

    if (!mounted || accepted != true) {
      disposeDrafts();
      return;
    }

    final tasks = taskDrafts.map((draft) {
      final dependencies = (draft['dependsOn'] as TextEditingController)
          .text
          .split(',')
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList();
      return <String, dynamic>{
        'task_id': (draft['taskId'] as TextEditingController).text.trim(),
        'agent_id': draft['agentId'] as String,
        'description': (draft['description'] as TextEditingController).text.trim(),
        'depends_on': dependencies,
      };
    }).toList();

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final plan = await widget.api.createAgentPlan(
        projectId: projectId,
        title: title.text.trim(),
        tasks: tasks,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تم حفظ الخطة ${plan['plan_id']} بترتيب ${(plan['topological_order'] as List).join(' ← ')}. لا يوجد تنفيذ تلقائي.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      disposeDrafts();
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _planCard(Map<String, dynamic> plan) {
    final tasks = (plan['tasks'] as List? ?? const []).whereType<Map>().toList();
    final order = (plan['topological_order'] as List? ?? const []).join(' → ');
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(plan['title']?.toString() ?? 'خطة متعددة الوكلاء',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('الحالة: ${_statusLabel(plan['status']?.toString())}'),
            Text('ترتيب الاعتماديات: $order',
                textDirection: TextDirection.ltr),
            for (final task in tasks)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.account_tree_outlined),
                title: Text(task['task_id']?.toString() ?? ''),
                subtitle: Text(
                  '${task['description']}\nالوكيل: ${task['agent_id']}'
                  '${(task['depends_on'] as List?)?.isEmpty == true ? '' : '\nتعتمد على: ${(task['depends_on'] as List).join(', ')}'}',
                ),
              ),
            const Text(
              'الخطة محفوظة ولم يتم تشغيل أي مهمة.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createRun() async {
    final agentId = _selectedAgentId;
    final projectId = _selectedProjectId;
    if (agentId == null || projectId == null) {
      setState(() => _error = 'اختر وكيلاً ومشروعاً أولاً.');
      return;
    }
    if (_runTitle.text.trim().isEmpty || _runPrompt.text.trim().isEmpty) {
      setState(() => _error = 'أدخل عنوان الخطة والتعليمات.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final run = await widget.api.createAgentRun(
        agentId: agentId,
        projectId: projectId,
        title: _runTitle.text.trim(),
        prompt: _runPrompt.text.trim(),
      );
      _runTitle.clear();
      _runPrompt.clear();
      await _load();
      _tabs.animateTo(1);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تم حفظ خطة الوكيل ${run['run_id']}. لم يبدأ تنفيذها.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _executeReadOnlyRun(Map<String, dynamic> run) async {
    final runId = run['run_id'] as String?;
    final projectId = run['project_id'] as String?;
    if (runId == null || projectId == null) return;
    final project = _projects.where((item) => item.id == projectId);
    if (project.isEmpty) {
      setState(() => _error = 'المشروع المرتبط بالخطة لم يعد متاحاً.');
      return;
    }
    final projectName = project.first.name;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأكيد تشغيل الوكيل — قراءة فقط'),
        content: Text(
          'سيقرأ الوكيل سياق المشروع "$projectName" عبر الأداة project.context، '
          'ثم يرسل السياق إلى مزود الذكاء الاصطناعي المحدد لإعداد النتيجة. '
          'لن ينفذ تغييرات أو يكتب ملفات أو يستخدم MCP أو shell أو أي أداة خارجية. '
          'لا يُستخدم سجل موافقة قديم كتصريح لهذا التشغيل.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.play_arrow),
            label: const Text('تأكيد التشغيل'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _executingRunIds.add(runId);
      _error = null;
    });
    try {
      final result = await widget.api.executeAgentRun(runId, confirm: true);
      await _load();
      if (!mounted) return;
      final status = result['status']?.toString();
      if (status == 'completed') {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('اكتمل تشغيل الوكيل'),
            content: SingleChildScrollView(
              child: SelectableText(result['result']?.toString() ?? ''),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        );
      } else if (status == 'cancelled') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إلغاء التشغيل.')),
        );
      } else {
        final error = result['error_message']?.toString();
        setState(() => _error = error?.isNotEmpty == true
            ? error
            : 'لم يكتمل تشغيل الوكيل.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      if (mounted) {
        setState(() => _executingRunIds.remove(runId));
        await _load();
      }
    }
  }

  Future<void> _requestReadApproval(Map<String, dynamic> run) async {
import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../workspace_shared.dart';

class RhmAgentsScreen extends StatefulWidget {
  const RhmAgentsScreen({super.key, required this.api});
  final RhmApiClient api;

  @override
  State<RhmAgentsScreen> createState() => _RhmAgentsScreenState();
}

class _RhmAgentsScreenState extends State<RhmAgentsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _runTitle = TextEditingController();
  final _runPrompt = TextEditingController();

  List<Map<String, dynamic>> _profiles = [];
  List<RhmProject> _projects = [];
  List<Map<String, dynamic>> _runs = [];
  List<Map<String, dynamic>> _plans = [];
  List<Map<String, dynamic>> _approvals = [];
  String? _selectedAgentId;
  String? _selectedProjectId;
  String? _error;
  bool _loading = true;
  bool _busy = false;
  final Set<String> _executingRunIds = {};

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _runTitle.dispose();
    _runPrompt.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        widget.api.listAgentProfiles(),
        widget.api.listProjects(),
        widget.api.listAgentRuns(),
        widget.api.listAgentApprovals(),
        widget.api.listAgentPlans(),
      ]);
      if (!mounted) return;
      final profiles = results[0] as List<Map<String, dynamic>>;
      final projects = results[1] as List<RhmProject>;
      setState(() {
        _profiles = profiles;
        _projects = projects;
        _runs = results[2] as List<Map<String, dynamic>>;
        _approvals = results[3] as List<Map<String, dynamic>>;
        _plans = results[4] as List<Map<String, dynamic>>;
        if (!_profiles.any((item) => item['agent_id'] == _selectedAgentId)) {
          _selectedAgentId = _profiles.isEmpty
              ? null
              : _profiles.first['agent_id'] as String?;
        }
        if (!_projects.any((item) => item.id == _selectedProjectId)) {
          _selectedProjectId = _projects.isEmpty ? null : _projects.first.id;
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createProfile() async {
    final name = TextEditingController();
    final role = TextEditingController(text: 'project_planner');
    final instructions = TextEditingController(
      text: 'Analyze the selected project context and prepare a plan. '
          'Do not execute external actions.',
    );
    final description = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('إنشاء ملف وكيل'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'اسم الوكيل'),
              ),
              TextField(
                controller: role,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'الدور'),
              ),
              TextField(
                controller: description,
                maxLength: 2000,
                decoration: const InputDecoration(labelText: 'الوصف'),
              ),
              TextField(
                controller: instructions,
                minLines: 3,
                maxLines: 6,
                maxLength: 12000,
                decoration: const InputDecoration(
                  labelText: 'تعليمات الوكيل',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'يمكن للوكيل قراءة سياق المشروع فقط بعد منحه صلاحية صريحة. '
                'مرحلة التنفيذ الحالية لا تسمح بالكتابة أو MCP أو shell أو الأدوات الخارجية.',
                style: TextStyle(fontSize: 12),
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
              if (name.text.trim().isEmpty ||
                  role.text.trim().isEmpty ||
                  instructions.text.trim().length < 12) {
                return;
              }
              Navigator.pop(dialogContext, true);
            },
            child: const Text('إنشاء'),
          ),
        ],
      ),
    );
    if (!mounted || result != true) {
      name.dispose();
      role.dispose();
      instructions.dispose();
      description.dispose();
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await widget.api.createAgentProfile(
        name: name.text.trim(),
        role: role.text.trim(),
        instructions: instructions.text.trim(),
        description: description.text.trim(),
        capabilities: const ['project.read'],
        allowedTools: const ['project.context'],
      );
      _selectedAgentId = created['agent_id'] as String;
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      name.dispose();
      role.dispose();
      instructions.dispose();
      description.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleProfile(Map<String, dynamic> profile) async {
    final id = profile['agent_id'] as String?;
    if (id == null) return;
    final enabled = profile['enabled'] != true;
    try {
      await widget.api.setAgentEnabled(id, enabled: enabled);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    }
  }

  Future<void> _grantReadOnlyProject(Map<String, dynamic> profile) async {
    final projectId = _selectedProjectId;
    final agentId = profile['agent_id'] as String?;
    if (projectId == null || agentId == null) {
      setState(() => _error = 'أنشئ مشروعاً واختره أولاً.');
      return;
    }
    String projectName = projectId;
    for (final item in _projects) {
      if (item.id == projectId) {
        projectName = item.name;
        break;
      }
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('منح صلاحية قراءة مشروع'),
        content: Text(
          'سيُسمح للوكيل «${profile['name']}» بطلب صلاحية قراءة «$projectName». '
          'هذا لا ينفّذ أدوات أو إجراءات خارجية.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تأكيد المنح'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    try {
      await widget.api.grantAgentProject(
        agentId,
        projectId,
        capabilities: const ['project.read'],
        allowedTools: const ['read_project'],
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تسجيل صلاحية القراءة للمشروع.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    }
  }

  Future<void> _createMultiAgentPlan() async {
    final projectId = _selectedProjectId;
    if (projectId == null || _profiles.isEmpty) {
      setState(() => _error = 'اختر مشروعاً وأنشئ ملف وكيل واحداً على الأقل.');
      return;
    }
    final title = TextEditingController(text: 'خطة عمل متعددة الوكلاء');
    final taskDrafts = <Map<String, dynamic>>[
      {
        'taskId': TextEditingController(text: 'research'),
        'description': TextEditingController(),
        'dependsOn': TextEditingController(),
        'agentId': _selectedAgentId,
      },
      {
        'taskId': TextEditingController(text: 'review'),
        'description': TextEditingController(),
        'dependsOn': TextEditingController(text: 'research'),
        'agentId': _selectedAgentId,
      },
    ];
    void disposeDrafts() {
      title.dispose();
      for (final draft in taskDrafts) {
        (draft['taskId'] as TextEditingController).dispose();
        (draft['description'] as TextEditingController).dispose();
        (draft['dependsOn'] as TextEditingController).dispose();
      }
    }

    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, updateDialog) => AlertDialog(
          title: const Text('خطة متعددة الوكلاء'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: title,
                    maxLength: 200,
                    decoration: const InputDecoration(labelText: 'عنوان الخطة'),
                  ),
                  const SizedBox(height: 12),
                  for (var index = 0; index < taskDrafts.length; index++) ...[
                    Card(
                      elevation: 0,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'المهمة ${index + 1}',
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                ),
                                if (taskDrafts.length > 1)
                                  IconButton(
                                    tooltip: 'إزالة المهمة',
                                    onPressed: () => updateDialog(() {
                                      final removed = taskDrafts.removeAt(index);
                                      (removed['taskId'] as TextEditingController).dispose();
                                      (removed['description'] as TextEditingController).dispose();
                                      (removed['dependsOn'] as TextEditingController).dispose();
                                    }),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                              ],
                            ),
                            TextField(
                              controller: taskDrafts[index]['taskId'] as TextEditingController,
                              maxLength: 128,
                              decoration: const InputDecoration(labelText: 'معرّف المهمة'),
                            ),
                            DropdownButtonFormField<String>(
                              initialValue: taskDrafts[index]['agentId'] as String?,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'الوكيل المسؤول'),
                              items: _profiles.map((profile) => DropdownMenuItem<String>(
                                value: profile['agent_id'] as String?,
                                child: Text(profile['name']?.toString() ?? ''),
                              )).toList(),
                              onChanged: (value) => updateDialog(
                                () => taskDrafts[index]['agentId'] = value,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: taskDrafts[index]['description'] as TextEditingController,
                              minLines: 2,
                              maxLines: 4,
                              maxLength: 4000,
                              decoration: const InputDecoration(
                                labelText: 'وصف المهمة',
                                alignLabelWithHint: true,
                              ),
                            ),
                            TextField(
                              controller: taskDrafts[index]['dependsOn'] as TextEditingController,
                              decoration: const InputDecoration(
                                labelText: 'تعتمد على (معرّفات مفصولة بفواصل)',
                                helperText: 'اتركها فارغة إذا لم توجد تبعيات.',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  OutlinedButton.icon(
                    onPressed: taskDrafts.length >= 20
                        ? null
                        : () => updateDialog(() {
                              final index = taskDrafts.length + 1;
                              taskDrafts.add({
                                'taskId': TextEditingController(text: 'task-$index'),
                                'description': TextEditingController(),
                                'dependsOn': TextEditingController(),
                                'agentId': _selectedAgentId,
                              });
                            }),
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة مهمة'),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'سيتم التحقق من التبعيات والدورات وترخيص كل وكيل للمشروع قبل حفظ الخطة. لا يتم جدولة التنفيذ.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (title.text.trim().isEmpty ||
                    taskDrafts.isEmpty ||
                    taskDrafts.any((draft) =>
                        (draft['taskId'] as TextEditingController).text.trim().isEmpty ||
                        (draft['description'] as TextEditingController).text.trim().isEmpty ||
                        draft['agentId'] == null)) {
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('التحقق وحفظ الخطة'),
            ),
          ],
        ),
      ),
    );

    if (!mounted || accepted != true) {
      disposeDrafts();
      return;
    }

    final tasks = taskDrafts.map((draft) {
      final dependencies = (draft['dependsOn'] as TextEditingController)
          .text
          .split(',')
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList();
      return <String, dynamic>{
        'task_id': (draft['taskId'] as TextEditingController).text.trim(),
        'agent_id': draft['agentId'] as String,
        'description': (draft['description'] as TextEditingController).text.trim(),
        'depends_on': dependencies,
      };
    }).toList();

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final plan = await widget.api.createAgentPlan(
        projectId: projectId,
        title: title.text.trim(),
        tasks: tasks,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تم حفظ الخطة ${plan['plan_id']} بترتيب ${(plan['topological_order'] as List).join(' ← ')}. لا يوجد تنفيذ تلقائي.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      disposeDrafts();
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _planCard(Map<String, dynamic> plan) {
    final tasks = (plan['tasks'] as List? ?? const []).whereType<Map>().toList();
    final order = (plan['topological_order'] as List? ?? const []).join(' → ');
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(plan['title']?.toString() ?? 'خطة متعددة الوكلاء',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('الحالة: ${_statusLabel(plan['status']?.toString())}'),
            Text('ترتيب الاعتماديات: $order',
                textDirection: TextDirection.ltr),
            for (final task in tasks)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.account_tree_outlined),
                title: Text(task['task_id']?.toString() ?? ''),
                subtitle: Text(
                  '${task['description']}\nالوكيل: ${task['agent_id']}'
                  '${(task['depends_on'] as List?)?.isEmpty == true ? '' : '\nتعتمد على: ${(task['depends_on'] as List).join(', ')}'}',
                ),
              ),
            const Text(
              'الخطة محفوظة ولم يتم تشغيل أي مهمة.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createRun() async {
    final agentId = _selectedAgentId;
    final projectId = _selectedProjectId;
    if (agentId == null || projectId == null) {
      setState(() => _error = 'اختر وكيلاً ومشروعاً أولاً.');
      return;
    }
    if (_runTitle.text.trim().isEmpty || _runPrompt.text.trim().isEmpty) {
      setState(() => _error = 'أدخل عنوان الخطة والتعليمات.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final run = await widget.api.createAgentRun(
        agentId: agentId,
        projectId: projectId,
        title: _runTitle.text.trim(),
        prompt: _runPrompt.text.trim(),
      );
      _runTitle.clear();
      _runPrompt.clear();
      await _load();
      _tabs.animateTo(1);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تم حفظ خطة الوكيل ${run['run_id']}. لم يبدأ تنفيذها.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _executeReadOnlyRun(Map<String, dynamic> run) async {
    final runId = run['run_id'] as String?;
    final projectId = run['project_id'] as String?;
    if (runId == null || projectId == null) return;
    final project = _projects.where((item) => item.id == projectId);
    if (project.isEmpty) {
      setState(() => _error = 'المشروع المرتبط بالخطة لم يعد متاحاً.');
      return;
    }
    final projectName = project.first.name;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأكيد تشغيل الوكيل — قراءة فقط'),
        content: Text(
          'سيقرأ الوكيل سياق المشروع "$projectName" عبر الأداة project.context، '
          'ثم يرسل السياق إلى مزود الذكاء الاصطناعي المحدد لإعداد النتيجة. '
          'لن ينفذ تغييرات أو يكتب ملفات أو يستخدم MCP أو shell أو أي أداة خارجية. '
          'لا يُستخدم سجل موافقة قديم كتصريح لهذا التشغيل.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.play_arrow),
            label: const Text('تأكيد التشغيل'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _executingRunIds.add(runId);
      _error = null;
    });
    try {
      final result = await widget.api.executeAgentRun(runId, confirm: true);
      await _load();
      if (!mounted) return;
      final status = result['status']?.toString();
      if (status == 'completed') {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('اكتمل تشغيل الوكيل'),
            content: SingleChildScrollView(
              child: SelectableText(result['result']?.toString() ?? ''),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        );
      } else if (status == 'cancelled') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إلغاء التشغيل.')),
        );
      } else {
        final error = result['error_message']?.toString();
        setState(() => _error = error?.isNotEmpty == true
            ? error
            : 'لم يكتمل تشغيل الوكيل.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    } finally {
      if (mounted) {
        setState(() => _executingRunIds.remove(runId));
        await _load();
      }
    }
  }

  Future<void> _requestReadApproval(Map<String, dynamic> run) async {
    final runId = run['run_id'] as String?;
    final projectId = run['project_id'] as String?;
    if (runId == null || projectId == null) return;
    final project = _projects.where((item) => item.id == projectId);
    if (project.isEmpty) return;
    final projectName = project.first.name;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('طلب مراجعة إجراء قراءة'),
        content: const Text(
          'سيُنشأ سجل موافقة دائم لعملية read_project. لا يقوم هذا الزر بتنفيذ الأداة حتى عند قبول الطلب.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('إنشاء طلب مراجعة'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    try {
      await widget.api.createAgentApproval(
        runId: runId,
        summary: 'مراجعة سياق المشروع للوكيل',
        operationName: 'read_project',
        operationArguments: {'project_id': projectId},
        requestedCapabilities: const ['project.read'],
        requestedTools: const ['read_project'],
      );
      await _load();
      _tabs.animateTo(2);
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    }
  }

  Future<void> _decideApproval(
    Map<String, dynamic> approval, {
    required bool approve,
  }) async {
    final id = approval['approval_id'] as String?;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(approve ? 'قبول طلب المراجعة' : 'رفض طلب المراجعة'),
        content: Text(
          approve
              ? 'سيُسجل قرار قبول المراجعة فقط. لن يتم تشغيل الأداة أو تنفيذ أي تغيير.'
              : 'سيُسجل رفض الطلب، ولن يتم تنفيذ الإجراء.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(approve ? 'تأكيد القبول' : 'تأكيد الرفض'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.decideAgentApproval(
        id,
        decision: approve ? 'approved' : 'rejected',
        confirm: true,
      );
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    }
  }

  Future<void> _cancelRun(Map<String, dynamic> run) async {
    final id = run['run_id'] as String?;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('إلغاء الخطة'),
        content: Text(
          run['status'] == 'running' || _executingRunIds.contains(id)
              ? 'سيُطلب إيقاف الوكيل. إذا كان طلب النموذج جارياً فقد يكتمل الطلب الحالي، ثم يتوقف التنفيذ قبل المرحلة التالية. لا يمكن إلغاء طلب المزود لحظياً في هذه النسخة.'
              : 'سيُلغى سجل الخطة قبل بدء التنفيذ.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تأكيد الإلغاء'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.cancelAgentRun(id, confirm: true);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = workspaceErrorText(error));
    }
  }

  String _statusLabel(String? status) => switch (status) {
        'planned' => 'مخطط',
        'queued' => 'في قائمة الانتظار',
        'awaiting_approval' => 'بانتظار الموافقة',
        'approved' => 'مقبول للمراجعة',
        'rejected' => 'مرفوض',
        'cancelled' => 'ملغى',
        'completed' => 'مكتمل',
        'failed' => 'فشل',
        'running' => 'قيد التنفيذ',
        'blocked' => 'محظور',
        _ => status ?? 'غير معروف',
      };

  Widget _profileCard(Map<String, dynamic> profile) {
    final id = profile['agent_id'] as String? ?? '';
    final enabled = profile['enabled'] == true;
    final selected = id == _selectedAgentId;
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const CircleAvatar(child: Icon(Icons.smart_toy_outlined)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(profile['name']?.toString() ?? id,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(profile['role']?.toString() ?? '',
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                Switch(
                  value: enabled,
                  onChanged: _busy ? null : (_) => _toggleProfile(profile),
                ),
              ],
            ),
            Text(
              enabled ? 'مفعّل · القراءة تقتصر على سياق المشروع بعد المنح والتأكيد.' : 'معطّل',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => setState(() => _selectedAgentId = id),
                  child: Text(selected ? 'محدد' : 'اختيار'),
                ),
                OutlinedButton.icon(
                  onPressed: enabled && !_busy
                      ? () => _grantReadOnlyProject(profile)
                      : null,
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('منح قراءة مشروع'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _runCard(Map<String, dynamic> run) {
    final runId = run['run_id'] as String? ?? '';
    final status = run['status']?.toString();
    final planned = status == 'planned';
    final running = status == 'running' || _executingRunIds.contains(runId);
    final result = run['result']?.toString();
    final error = run['error_message']?.toString();
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(run['title']?.toString() ?? 'خطة وكيل',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('الحالة: ${_statusLabel(running ? 'running' : status)}'),
            Text('المعرف: $runId',
                textDirection: TextDirection.ltr,
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            if (planned)
              const Text(
                'جاهز للتشغيل بعد تأكيدك. الأداة الوحيدة: project.context للقراءة فقط. '
                'لا توجد كتابة أو MCP أو أوامر نظام.',
                style: TextStyle(fontSize: 12),
              ),
            if (running) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              const Text(
                'يجري قراءة سياق المشروع وتوليد النتيجة. الإلغاء تعاوني بين المراحل.',
                style: TextStyle(fontSize: 12),
              ),
            ],
            if (status == 'completed' && result != null)
              SelectableText(
                result,
                maxLines: 8,
              ),
            if (status == 'failed' && error != null)
              Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (planned || running)
              Wrap(
                spacing: 8,
                children: [
                  if (planned && run['can_execute'] != false)
                    FilledButton.icon(
                      onPressed: _busy ? null : () => _executeReadOnlyRun(run),
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('تنفيذ قراءة آمنة'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => _cancelRun(run),
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: Text(running ? 'إلغاء التشغيل' : 'إلغاء الخطة'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _approvalCard(Map<String, dynamic> approval) {
    final status = approval['status']?.toString() ?? '';
    final pending = status == 'pending';
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(approval['summary']?.toString() ?? 'طلب موافقة',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('الأداة: ${approval['operation_name']}'),
            Text('الحالة: ${_statusLabel(status)}'),
            Text('معرف التشغيل: ${approval['run_id']}',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            const Text(
              'قرار المراجعة لا ينفّذ الأداة ولا يشغّل الوكيل.',
              style: TextStyle(fontSize: 12),
            ),
            if (pending)
              Wrap(
                spacing: 8,
                children: [
                  FilledButton(
                    onPressed: () => _decideApproval(approval, approve: true),
                    child: const Text('قبول المراجعة'),
                  ),
                  OutlinedButton(
                    onPressed: () => _decideApproval(approval, approve: false),
                    child: const Text('رفض'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _plansTab() => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_profiles.isEmpty)
            const Text('أنشئ ملف وكيل أولاً من تبويب الوكلاء.'),
          DropdownButtonFormField<String>(
            key: ValueKey(_selectedAgentId),
            initialValue: _selectedAgentId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'الوكيل'),
            items: _profiles
                .map((item) => DropdownMenuItem<String>(
                      value: item['agent_id'] as String?,
                      child: Text(item['name']?.toString() ?? ''),
                    ))
                .toList(),
            onChanged: _profiles.isEmpty
                ? null
                : (value) => setState(() => _selectedAgentId = value),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey(_selectedProjectId),
            initialValue: _selectedProjectId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'المشروع'),
            items: _projects
                .map((project) => DropdownMenuItem<String>(
                      value: project.id,
                      child: Text(project.name),
                    ))
                .toList(),
            onChanged: _projects.isEmpty
                ? null
                : (value) => setState(() => _selectedProjectId = value),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _runTitle,
            maxLength: 200,
            decoration: const InputDecoration(labelText: 'عنوان الخطة'),
          ),
          TextField(
            controller: _runPrompt,
            minLines: 2,
            maxLines: 5,
            maxLength: 20000,
            decoration: const InputDecoration(labelText: 'تعليمات التخطيط'),
          ),
          FilledButton.icon(
            onPressed: _busy || _profiles.isEmpty || _projects.isEmpty
                ? null
                : _createRun,
            icon: const Icon(Icons.playlist_add),
            label: const Text('حفظ خطة وكيل'),
          ),
          FilledButton.icon(
            onPressed: _busy ? null : _createMultiAgentPlan,
            icon: const Icon(Icons.account_tree_outlined),
            label: const Text('إنشاء خطة متعددة الوكلاء'),
          ),
          const SizedBox(height: 16),
          Text('خطط توزيع المهام (${_plans.length})',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          for (final plan in _plans) _planCard(plan),
          const SizedBox(height: 18),
          Text('خطط تشغيل وكيل منفرد (${_runs.length})',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          for (final run in _runs) _runCard(run),
        ],
      );

  Widget _approvalsTab() => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Text(
            'تُحفظ الموافقات والرفض كسجلات مراجعة. لا توجد أداة تنفيذ مرتبطة بهذه الشاشة.',
            style: TextStyle(height: 1.5),
          ),
          const SizedBox(height: 12),
          for (final approval in _approvals) _approvalCard(approval),
          if (_approvals.isEmpty)
            const Text('لا توجد طلبات مراجعة بعد.'),
        ],
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('الوكلاء والموافقات'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              onPressed: _busy || _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: TabBar(
            controller: _tabs,
            tabs: const [
              Tab(icon: Icon(Icons.smart_toy_outlined), text: 'الوكلاء'),
              Tab(icon: Icon(Icons.account_tree_outlined), text: 'الخطط'),
              Tab(icon: Icon(Icons.fact_check_outlined), text: 'الموافقات'),
            ],
          ),
        ),
        body: _loading
            ? workspaceLoadingWidget()
            : Column(
                children: [
                  if (_error != null)
                    Material(
                      color: Theme.of(context).colorScheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Text(_error!),
                      ),
                    ),
                  Expanded(
                    child: TabBarView(
                      controller: _tabs,
                      children: [
                        ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            const Text(
                              'ملفات الوكلاء وصلاحيات المشاريع. التنفيذ الخارجي معطّل في هذه النسخة.',
                              style: TextStyle(height: 1.5),
                            ),
                            const SizedBox(height: 10),
                            FilledButton.icon(
                              onPressed: _busy ? null : _createProfile,
                              icon: const Icon(Icons.add),
                              label: const Text('إنشاء ملف وكيل'),
                            ),
                            for (final profile in _profiles) _profileCard(profile),
                            if (_profiles.isEmpty)
                              const Text('لا توجد ملفات وكلاء محفوظة.'),
                          ],
                        ),
                        _plansTab(),
                        _approvalsTab(),
                      ],
                    ),
                  ),
                ],
              ),
      );
}
