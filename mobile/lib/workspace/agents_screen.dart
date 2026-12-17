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
  List<Map<String, dynamic>> _approvals = [];
  String? _selectedAgentId;
  String? _selectedProjectId;
  String? _error;
  bool _loading = true;
  bool _busy = false;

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
      ]);
      if (!mounted) return;
      final profiles = results[0] as List<Map<String, dynamic>>;
      final projects = results[1] as List<RhmProject>;
      setState(() {
        _profiles = profiles;
        _projects = projects;
        _runs = results[2] as List<Map<String, dynamic>>;
        _approvals = results[3] as List<Map<String, dynamic>>;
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
                'سيُنشأ الوكيل دون صلاحيات أدوات. امنحه صلاحية مشروع محددة لاحقاً. '
                'لا يوجد تنفيذ أو تشغيل أدوات في هذه النسخة.',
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
    final project = _projects.where((item) => item.id == projectId).firstOrNull;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('منح صلاحية قراءة مشروع'),
        content: Text(
          'سيُسمح للوكيل «${profile['name']}» بطلب صلاحية قراءة «${project?.name ?? projectId}». '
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

  Future<void> _requestReadApproval(Map<String, dynamic> run) async {
    final runId = run['run_id'] as String?;
    final projectId = run['project_id'] as String?;
    if (runId == null || projectId == null) return;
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
        content: const Text('سيُلغى سجل الخطة إذا لم يبدأ تنفيذها. لا توجد مهمة نشطة لإيقافها.'),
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
              enabled ? 'مفعّل · لا يملك منفّذاً للأدوات في Android بعد.' : 'معطّل',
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
    final status = run['status']?.toString();
    final planned = status == 'planned';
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
            Text('الحالة: ${_statusLabel(status)}'),
            Text('المعرف: ${run['run_id']}',
                textDirection: TextDirection.ltr,
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            const Text(
              'هذه خطة محفوظة فقط. لا توجد مهام خلفية أو استدعاءات أدوات قيد التنفيذ.',
              style: TextStyle(fontSize: 12),
            ),
            if (planned)
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _requestReadApproval(run),
                    icon: const Icon(Icons.rule_outlined),
                    label: const Text('طلب مراجعة قراءة'),
                  ),
                  TextButton(
                    onPressed: () => _cancelRun(run),
                    child: const Text('إلغاء الخطة'),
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
            value: _selectedAgentId,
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
            value: _selectedProjectId,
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
          const SizedBox(height: 18),
          Text('الخطط المحفوظة (${_runs.length})',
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
