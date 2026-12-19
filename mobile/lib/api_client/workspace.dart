part of '../api_client.dart';

extension RhmWorkspaceApi on RhmApiClient {
  Future<List<RhmProject>> listProjects({int limit = 50}) async {
    final uri = _endpoint('projects').replace(
      queryParameters: {'limit': '$limit'},
    );
    final response = await _send(http.Request('GET', uri));
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل المشاريع (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! List) throw const RhmApiException('استجابة المشاريع غير صالحة.');
    return data.map(RhmProject.fromJson).toList();
  }

  Future<RhmProjectPage> listProjectsPage({
    int limit = 50,
    String? before,
  }) async {
    final query = <String, String>{'limit': '$limit'};
    if (before != null && before.isNotEmpty) query['before'] = before;
    final uri = _endpoint('projects/page').replace(queryParameters: query);
    final response = await _send(http.Request('GET', uri));
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل صفحة المشاريع (HTTP ${response.statusCode}).');
    }
    return RhmProjectPage.fromJson(_decode(response));
  }

  Future<RhmProject> createProject(String name, {String? description}) async {
    final request = http.Request('POST', _endpoint('projects'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'name': name, 'description': description});
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر إنشاء المشروع (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic> ||
        data['id'] is! String ||
        data['name'] is! String) {
      throw const RhmApiException('استجابة إنشاء المشروع غير صالحة.');
    }
    return RhmProject(
      id: data['id'] as String,
      name: data['name'] as String,
      description: data['description'] as String?,
      status: data['status'] as String? ?? 'active',
    );
  }

  Future<RhmProject> updateProject(
    String id, {
    String? name,
    String? description,
    bool clearDescription = false,
    String? status,
  }) async {
    final changes = <String, dynamic>{
      if (name != null) 'name': name,
      if (description != null) 'description': description,
      if (clearDescription) 'description': null,
      if (status != null) 'status': status,
    };
    if (changes.isEmpty) {
      throw const RhmApiException('حدد تعديلاً واحداً على الأقل للمشروع.');
    }
    final request = http.Request(
      'PATCH',
      _endpoint('projects/${Uri.encodeComponent(id)}'),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode(changes);
    final response = await _send(request);
    if (response.statusCode == 409) {
      throw const RhmApiException('يوجد مشروع آخر بهذا الاسم بالفعل.');
    }
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحديث المشروع (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic> || data['id'] is! String || data['name'] is! String) {
      throw const RhmApiException('استجابة تحديث المشروع غير صالحة.');
    }
    return RhmProject.fromJson(data);
  }

  Future<Map<String, dynamic>> getProjectContext(String projectName) async {
    final uri = _endpoint('projects/${Uri.encodeComponent(projectName)}/context');
    final response = await _send(http.Request('GET', uri));
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل سياق المشروع (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic>) {
      throw const RhmApiException('استجابة سياق المشروع غير صالحة.');
    }
    return data;
  }

  Future<List<RhmTask>> listTasks({String? projectName}) async {
    final uri = _endpoint('tasks').replace(
      queryParameters: projectName == null || projectName.isEmpty
          ? null
          : {'project_name': projectName},
    );
    final response = await _send(http.Request('GET', uri));
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل المهام (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! List) throw const RhmApiException('استجابة المهام غير صالحة.');
    return data.map(RhmTask.fromJson).toList();
  }

  Future<RhmTaskPage> listTasksPage({
    String? projectName,
    int limit = 50,
    String? before,
  }) async {
    final query = <String, String>{'limit': '$limit'};
    if (projectName != null && projectName.isNotEmpty) {
      query['project_name'] = projectName;
    }
    if (before != null && before.isNotEmpty) query['before'] = before;
    final uri = _endpoint('tasks/page').replace(queryParameters: query);
    final response = await _send(http.Request('GET', uri));
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل صفحة المهام (HTTP ${response.statusCode}).');
    }
    return RhmTaskPage.fromJson(_decode(response));
  }

  Future<RhmTask> createTask(
    String title, {
    String? projectName,
    String? description,
    String priority = 'normal',
  }) async {
    final request = http.Request('POST', _endpoint('tasks'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({
        'title': title,
        'project_name': projectName,
        'description': description,
        'priority': priority,
      });
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر إنشاء المهمة (HTTP ${response.statusCode}).');
    }
    return RhmTask.fromJson(_decode(response));
  }

  Future<RhmTask> updateTask(
    String id, {
    String? status,
    String? priority,
    String? title,
    String? description,
    bool clearDescription = false,
  }) async {
    final changes = <String, dynamic>{
      if (status != null) 'status': status,
      if (priority != null) 'priority': priority,
      if (title != null) 'title': title,
      if (description != null) 'description': description,
      if (clearDescription) 'description': null,
    };
    if (changes.isEmpty) {
      throw const RhmApiException('حدد تغييرًا واحدًا على الأقل للمهمة.');
    }
    final request = http.Request(
      'PATCH',
      _endpoint('tasks/${Uri.encodeComponent(id)}'),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode(changes);
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحديث المهمة (HTTP ${response.statusCode}).');
    }
    return RhmTask.fromJson(_decode(response));
  }

  Future<void> deleteTask(String id) async {
    final request = http.Request(
      'DELETE',
      _endpoint('tasks/${Uri.encodeComponent(id)}'),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'confirm': true});
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر حذف المهمة (HTTP ${response.statusCode}).');
    }
  }

  Future<List<RhmMemory>> listMemories({
    int limit = 50,
    int offset = 0,
    String? projectName,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
      if (projectName != null && projectName.isNotEmpty)
        'project_name': projectName,
    };
    final uri = _endpoint('memories').replace(queryParameters: query);
    final response = await _send(http.Request('GET', uri));
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل الذاكرة (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! List) throw const RhmApiException('استجابة الذاكرة غير صالحة.');
    return data.map(RhmMemory.fromJson).toList();
  }

  Future<List<RhmMemory>> searchMemories(String query, {int limit = 20}) async {
    final uri = _endpoint('memories/search').replace(
      queryParameters: {'q': query, 'limit': '$limit'},
    );
    final response = await _send(http.Request('GET', uri));
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر البحث في الذاكرة (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! List) throw const RhmApiException('استجابة البحث غير صالحة.');
    return data.map(RhmMemory.fromJson).toList();
  }

  Future<RhmMemory> createMemory(
    String content, {
    String kind = 'semantic',
    double importance = 0.5,
    double confidence = 0.7,
    String? projectName,
  }) async {
    final request = http.Request('POST', _endpoint('memories'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({
        'content': content,
        'kind': kind,
        'importance': importance,
        'confidence': confidence,
        'project_name': projectName,
      });
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر حفظ الذاكرة (HTTP ${response.statusCode}).');
    }
    return RhmMemory.fromJson(_decode(response));
  }

  Future<RhmMemory> updateMemory(
    String id, {
    String? content,
    String? kind,
    double? importance,
    double? confidence,
  }) async {
    final changes = <String, dynamic>{
      if (content != null) 'content': content,
      if (kind != null) 'kind': kind,
      if (importance != null) 'importance': importance,
      if (confidence != null) 'confidence': confidence,
    };
    if (changes.isEmpty) {
      throw const RhmApiException('حدد تعديلًا واحدًا على الأقل للذاكرة.');
    }
    final request = http.Request(
      'PATCH',
      _endpoint('memories/${Uri.encodeComponent(id)}'),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode(changes);
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تعديل الذاكرة (HTTP ${response.statusCode}).');
    }
    return RhmMemory.fromJson(_decode(response));
  }

  Future<void> deleteMemory(String id) async {
    final uri = _endpoint('memories/${Uri.encodeComponent(id)}').replace(
      queryParameters: {'confirm': 'true'},
    );
    final request = http.Request('DELETE', uri)
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'confirm': true});
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر حذف الذاكرة (HTTP ${response.statusCode}).');
    }
  }

  Future<List<RhmDevice>> listDevices() async {
    final response = await _send(http.Request('GET', _endpoint('devices')));
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل الأجهزة (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! List) throw const RhmApiException('استجابة الأجهزة غير صالحة.');
    return data.map(RhmDevice.fromJson).toList();
  }

  Future<void> revokeDevice(String id) async {
    final request = http.Request(
      'POST',
      _endpoint('devices/${Uri.encodeComponent(id)}/revoke'),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'confirm': true});
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر إلغاء اعتماد الجهاز (HTTP ${response.statusCode}).');
    }
  }

  Future<List<RhmAuditEvent>> listActivityEvents({
    int limit = 50,
    int offset = 0,
    String? eventType,
    String? entityType,
  }) async {
    if (limit < 1 || limit > 100 || offset < 0 || offset > 100000) {
      throw const RhmApiException('معاملات صفحة النشاط غير صالحة.');
    }
    final query = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
      if (eventType != null && eventType.isNotEmpty) 'event_type': eventType,
      if (entityType != null && entityType.isNotEmpty) 'entity_type': entityType,
    };
    final uri = _endpoint('activity').replace(queryParameters: query);
    final response = await _send(http.Request('GET', uri));
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل النشاط (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! List) throw const RhmApiException('استجابة النشاط غير صالحة.');
    return data.map(RhmAuditEvent.fromJson).toList();
  }

  Future<List<RhmAuditEvent>> listAuditEvents({
    int limit = 50,
    int offset = 0,
  }) async {
    final uri = _endpoint('audit').replace(
      queryParameters: {'limit': '$limit', 'offset': '$offset'},
    );
    final response = await _send(http.Request('GET', uri));
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل سجل التدقيق (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! List) throw const RhmApiException('استجابة سجل التدقيق غير صالحة.');
    return data.map(RhmAuditEvent.fromJson).toList();
  }

  Future<List<Map<String, dynamic>>> listLocalFiles({
    String? projectId,
    int limit = 50,
    int offset = 0,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
      if (projectId != null && projectId.isNotEmpty) 'project_id': projectId,
    };
    final response = await _send(
      http.Request('GET', _endpoint('files').replace(queryParameters: query)),
    );
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل الملفات (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! List) throw const RhmApiException('استجابة الملفات غير صالحة.');
    return data.map((item) {
      if (item is! Map) throw const RhmApiException('بيانات ملف غير صالحة.');
      return Map<String, dynamic>.from(item);
    }).toList();
  }

  Future<Map<String, dynamic>> uploadLocalFile({
    required String name,
    required String mediaType,
    required List<int> bytes,
    String? projectId,
  }) async {
    if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
      throw const RhmApiException('حجم الملف يجب ألا يتجاوز 10 MiB.');
    }
    final request = http.Request('POST', _endpoint('files'))
      ..headers['content-type'] = mediaType
      ..headers['x-rhm-file-name'] = Uri.encodeComponent(name)
      ..bodyBytes = bytes;
    if (projectId != null && projectId.isNotEmpty) {
      request.headers['x-rhm-project-id'] = projectId;
    }
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر رفع الملف (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic> || data['file_id'] is! String) {
      throw const RhmApiException('استجابة رفع الملف غير صالحة.');
    }
    return data;
  }

  Future<List<int>> downloadLocalFile(String fileId) async {
    final response = await _send(
      http.Request(
        'GET',
        _endpoint('files/${Uri.encodeComponent(fileId)}/content'),
      ),
    );
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تنزيل الملف (HTTP ${response.statusCode}).');
    }
    if (response.bodyBytes.length > 10 * 1024 * 1024) {
      throw const RhmApiException('حجم الملف المستلم يتجاوز الحد المسموح.');
    }
    return response.bodyBytes;
  }

  Future<void> deleteLocalFile(
    String fileId, {
    required bool confirm,
  }) async {
    final request = http.Request(
      'DELETE',
      _endpoint('files/${Uri.encodeComponent(fileId)}'),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'confirm': confirm});
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر حذف الملف (HTTP ${response.statusCode}).');
    }
  }

  Future<List<Map<String, dynamic>>> listAgentProfiles() async {
    final response = await _send(http.Request('GET', _endpoint('agents')));
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل ملفات الوكلاء (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! List) throw const RhmApiException('استجابة الوكلاء غير صالحة.');
    return data.map((item) {
      if (item is! Map) throw const RhmApiException('ملف وكيل غير صالح.');
      return Map<String, dynamic>.from(item);
    }).toList();
  }

  Future<Map<String, dynamic>> createAgentProfile({
    required String name,
    required String role,
    required String instructions,
    String description = '',
    String? provider,
    String? model,
    List<String> capabilities = const [],
    List<String> allowedTools = const [],
    int maxSteps = 12,
    int timeoutSeconds = 300,
    int maxDelegationDepth = 0,
  }) async {
    final request = http.Request('POST', _endpoint('agents'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({
        'name': name,
        'role': role,
        'instructions': instructions,
        'description': description,
        'provider': provider,
        'model': model,
        'capabilities': capabilities,
        'allowed_tools': allowedTools,
        'max_steps': maxSteps,
        'timeout_seconds': timeoutSeconds,
        'max_delegation_depth': maxDelegationDepth,
      });
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر إنشاء الوكيل (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic> || data['agent_id'] is! String) {
      throw const RhmApiException('استجابة إنشاء الوكيل غير صالحة.');
    }
    return data;
  }

  Future<Map<String, dynamic>> setAgentEnabled(
    String agentId, {
    required bool enabled,
  }) async {
    final request = http.Request(
      'PATCH',
      _endpoint('agents/${Uri.encodeComponent(agentId)}/enabled'),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'enabled': enabled});
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحديث الوكيل (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic>) {
      throw const RhmApiException('استجابة تحديث الوكيل غير صالحة.');
    }
    return data;
  }

  Future<Map<String, dynamic>> grantAgentProject(
    String agentId,
    String projectId, {
    required List<String> capabilities,
    required List<String> allowedTools,
  }) async {
    final request = http.Request(
      'POST',
      _endpoint(
        'agents/${Uri.encodeComponent(agentId)}/projects/${Uri.encodeComponent(projectId)}/grant',
      ),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({
        'confirm': true,
        'capabilities': capabilities,
        'allowed_tools': allowedTools,
      });
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر منح صلاحية المشروع (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic>) {
      throw const RhmApiException('استجابة الصلاحيات غير صالحة.');
    }
    return data;
  }

  Future<List<Map<String, dynamic>>> listAgentRuns({
    String? projectId,
    String? agentId,
    int limit = 50,
    int offset = 0,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
      if (projectId != null && projectId.isNotEmpty) 'project_id': projectId,
      if (agentId != null && agentId.isNotEmpty) 'agent_id': agentId,
    };
    final response = await _send(
      http.Request('GET', _endpoint('agent-runs').replace(queryParameters: query)),
    );
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل تشغيلات الوكلاء (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! List) throw const RhmApiException('استجابة تشغيلات الوكلاء غير صالحة.');
    return data.map((item) {
      if (item is! Map) throw const RhmApiException('سجل تشغيل وكيل غير صالح.');
      return Map<String, dynamic>.from(item);
    }).toList();
  }

  Future<List<Map<String, dynamic>>> listAgentPlans({
    String? projectId,
    int limit = 50,
    int offset = 0,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
      if (projectId != null && projectId.isNotEmpty) 'project_id': projectId,
    };
    final response = await _send(
      http.Request('GET', _endpoint('agent-plans').replace(queryParameters: query)),
    );
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل خطط الوكلاء (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! List) throw const RhmApiException('استجابة خطط الوكلاء غير صالحة.');
    return data.map((item) {
      if (item is! Map) throw const RhmApiException('خطة وكيل غير صالحة.');
      return Map<String, dynamic>.from(item);
    }).toList();
  }

  Future<Map<String, dynamic>> createAgentPlan({
    required String projectId,
    required String title,
    required List<Map<String, dynamic>> tasks,
  }) async {
    final request = http.Request('POST', _endpoint('agent-plans'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({
        'project_id': projectId,
        'title': title,
        'tasks': tasks,
      });
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر حفظ خطة الوكلاء (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic> || data['plan_id'] is! String) {
      throw const RhmApiException('استجابة خطة الوكلاء غير صالحة.');
    }
    return data;
  }

  Future<Map<String, dynamic>> createAgentRun({
    required String agentId,
    required String projectId,
    required String title,
    required String prompt,
  }) async {
    final request = http.Request('POST', _endpoint('agent-runs'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({
        'agent_id': agentId,
        'project_id': projectId,
        'title': title,
        'prompt': prompt,
      });
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر إنشاء خطة الوكيل (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic> || data['run_id'] is! String) {
      throw const RhmApiException('استجابة خطة الوكيل غير صالحة.');
    }
    return data;
  }

  Future<Map<String, dynamic>> executeAgentRun(
    String runId, {
    required bool confirm,
  }) async {
    final request = http.Request(
      'POST',
      _endpoint('agent-runs/${Uri.encodeComponent(runId)}/execute'),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'confirm': confirm});
    final response = await _send(
      request,
      timeout: const Duration(seconds: 150),
    );
    if (response.statusCode != 200) {
      throw RhmApiException(
        'تعذر تنفيذ مهمة الوكيل للقراءة فقط (HTTP ${response.statusCode}).',
      );
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic> || data['run_id'] != runId) {
      throw const RhmApiException('استجابة تنفيذ الوكيل غير صالحة.');
    }
    return data;
  }

  Future<Map<String, dynamic>> cancelAgentRun(
    String runId, {
    required bool confirm,
  }) async {
    final request = http.Request(
      'POST',
      _endpoint('agent-runs/${Uri.encodeComponent(runId)}/cancel'),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'confirm': confirm});
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر إلغاء خطة الوكيل (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic>) {
      throw const RhmApiException('استجابة إلغاء الخطة غير صالحة.');
    }
    return data;
  }

  Future<List<Map<String, dynamic>>> listAgentApprovals({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      'offset': '$offset',
      if (status != null && status.isNotEmpty) 'status': status,
    };
    final response = await _send(
      http.Request('GET', _endpoint('agent-approvals').replace(queryParameters: query)),
    );
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل الموافقات (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! List) throw const RhmApiException('استجابة الموافقات غير صالحة.');
    return data.map((item) {
      if (item is! Map) throw const RhmApiException('سجل موافقة غير صالح.');
      return Map<String, dynamic>.from(item);
    }).toList();
  }

  Future<Map<String, dynamic>> createAgentApproval({
    required String runId,
    required String summary,
    required String operationName,
    required Map<String, dynamic> operationArguments,
    List<String> requestedCapabilities = const [],
    List<String> requestedTools = const [],
  }) async {
    final request = http.Request('POST', _endpoint('agent-approvals'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({
        'run_id': runId,
        'summary': summary,
        'operation_name': operationName,
        'operation_arguments': operationArguments,
        'requested_capabilities': requestedCapabilities,
        'requested_tools': requestedTools,
      });
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر إنشاء طلب الموافقة (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic> || data['approval_id'] is! String) {
      throw const RhmApiException('استجابة طلب الموافقة غير صالحة.');
    }
    return data;
  }

  Future<Map<String, dynamic>> decideAgentApproval(
    String approvalId, {
    required String decision,
    required bool confirm,
    String? note,
  }) async {
    final request = http.Request(
      'POST',
      _endpoint('agent-approvals/${Uri.encodeComponent(approvalId)}/decision'),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({
        'decision': decision,
        'note': note,
        'confirm': confirm,
      });
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تسجيل قرار الموافقة (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic>) {
      throw const RhmApiException('استجابة قرار الموافقة غير صالحة.');
    }
    return data;
  }

  Future<RhmAgentReply> runAgent(
    String prompt, {
    String? projectName,
    String? preferredProvider,
    String? preferredModel,
  }) async {
    if (prompt.trim().isEmpty) {
      throw const RhmApiException('اكتب طلبًا للوكيل أولًا.');
    }
    final request = http.Request('POST', _endpoint('agent'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({
        'prompt': prompt,
        'project_name': projectName,
        'preferred_provider': preferredProvider,
        'preferred_model': preferredModel,
        'allow_cloud_fallback': false,
      });
    final response = await _send(
      request,
      timeout: const Duration(minutes: 3),
    );
    if (response.statusCode != 200) {
      final data = _decode(response);
      final detail = data is Map<String, dynamic> && data['detail'] is String
          ? data['detail'] as String
          : 'HTTP ${response.statusCode}';
      throw RhmApiException('تعذر تشغيل الوكيل: $detail');
    }
    return RhmAgentReply.fromJson(_decode(response));
  }
}
