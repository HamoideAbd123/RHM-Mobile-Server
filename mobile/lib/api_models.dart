class RhmApiException implements Exception {
  const RhmApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class RhmChatReply {
  const RhmChatReply({
    required this.provider,
    required this.model,
    required this.content,
  });

  final String provider;
  final String model;
  final String content;

  factory RhmChatReply.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['provider'] is! String ||
        value['model'] is! String ||
        value['content'] is! String) {
      throw const RhmApiException('The RHM server returned an invalid response.');
    }
    return RhmChatReply(
      provider: value['provider'] as String,
      model: value['model'] as String,
      content: value['content'] as String,
    );
  }
}

class RhmModelCatalogEntry {
  const RhmModelCatalogEntry({
    required this.providerId,
    required this.modelId,
    required this.metadataSource,
    required this.metadataState,
    this.displayName,
    this.modelCapabilities,
    this.contextWindow,
    this.maxOutputTokens,
  });

  final String providerId;
  final String modelId;
  final String metadataSource;
  final String metadataState;
  final String? displayName;
  final Map<String, dynamic>? modelCapabilities;
  final int? contextWindow;
  final int? maxOutputTokens;

  factory RhmModelCatalogEntry.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['provider_id'] is! String ||
        value['model_id'] is! String ||
        value['metadata_source'] is! String ||
        value['metadata_state'] is! String ||
        (value['display_name'] != null && value['display_name'] is! String) ||
        (value['model_capabilities'] != null &&
            value['model_capabilities'] is! Map)) {
      throw const RhmApiException('Invalid model catalog entry.');
    }
    final rawCapabilities = value['model_capabilities'];
    final rawContext = value['context_window'];
    final rawOutput = value['max_output_tokens'];
    if ((rawContext != null && rawContext is! int) ||
        (rawOutput != null && rawOutput is! int)) {
      throw const RhmApiException('Invalid model capability limits.');
    }
    return RhmModelCatalogEntry(
      providerId: value['provider_id'] as String,
      modelId: value['model_id'] as String,
      metadataSource: value['metadata_source'] as String,
      metadataState: value['metadata_state'] as String,
      displayName: value['display_name'] as String?,
      modelCapabilities: rawCapabilities is Map
          ? Map<String, dynamic>.from(rawCapabilities)
          : null,
      contextWindow: rawContext as int?,
      maxOutputTokens: rawOutput as int?,
    );
  }
}

class RhmProviderAdapterInfo {
  const RhmProviderAdapterInfo({
    required this.adapterId,
    required this.protocol,
    required this.inputModalities,
    required this.outputModalities,
    required this.features,
    required this.capabilityScope,
  });

  final String adapterId;
  final String protocol;
  final List<String> inputModalities;
  final List<String> outputModalities;
  final Map<String, String> features;
  final String capabilityScope;

  factory RhmProviderAdapterInfo.fromJson(Object? value) {
    if (value is! Map ||
        value['adapter_id'] is! String ||
        value['protocol'] is! String ||
        value['input_modalities'] is! List ||
        value['output_modalities'] is! List ||
        value['features'] is! Map ||
        value['capability_scope'] is! String) {
      throw const RhmApiException('Invalid provider adapter descriptor.');
    }

    final input = value['input_modalities'] as List;
    final output = value['output_modalities'] as List;
    final rawFeatures = value['features'] as Map;
    if (input.any((item) => item is! String) ||
        output.any((item) => item is! String) ||
        rawFeatures.entries.any(
          (entry) => entry.key is! String || entry.value is! String,
        )) {
      throw const RhmApiException('Invalid provider adapter capability values.');
    }

    return RhmProviderAdapterInfo(
      adapterId: value['adapter_id'] as String,
      protocol: value['protocol'] as String,
      inputModalities: input.cast<String>().toList(growable: false),
      outputModalities: output.cast<String>().toList(growable: false),
      features: Map<String, String>.from(rawFeatures),
      capabilityScope: value['capability_scope'] as String,
    );
  }
}

class RhmProviderInfo {
  const RhmProviderInfo(
    this.provider,
    this.status,
    this.configured,
    this.models, {
    this.displayName,
    this.error,
    this.adapter,
    this.modelCatalog = const [],
  });

  final String provider;
  final String status;
  final bool configured;
  final List<String> models;
  final String? displayName;
  final String? error;
  final RhmProviderAdapterInfo? adapter;
  final List<RhmModelCatalogEntry> modelCatalog;

  // Compatibility getters keep call sites concise while the adapter remains
  // a distinct typed contract from model-specific catalog metadata.
  String? get adapterProtocol => adapter?.protocol;
  Map<String, String> get adapterFeatures => adapter?.features ?? const {};

  factory RhmProviderInfo.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const RhmApiException('Invalid provider information.');
    }
    final rawAdapter = value['adapter'];
    if (rawAdapter != null && rawAdapter is! Map) {
      throw const RhmApiException('Invalid provider adapter descriptor.');
    }
    final rawCatalog = value['model_catalog'];
    if (rawCatalog != null && rawCatalog is! List) {
      throw const RhmApiException('Invalid provider model catalog.');
    }

    return RhmProviderInfo(
      value['provider'] as String? ?? '',
      value['status'] as String? ?? 'unknown',
      value['configured'] == true,
      (value['models'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      displayName: value['display_name'] as String?,
      error: value['error'] as String?,
      adapter: rawAdapter == null
          ? null
          : RhmProviderAdapterInfo.fromJson(rawAdapter),
      modelCatalog: rawCatalog is List
          ? rawCatalog
              .map(RhmModelCatalogEntry.fromJson)
              .toList(growable: false)
          : const [],
    );
  }
}

class RhmConversation {
  const RhmConversation({
    required this.id,
    required this.title,
    this.projectName,
    this.projectScopeInitialized = false,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String title;
  final String? projectName;
  final bool projectScopeInitialized;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory RhmConversation.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! String ||
        value['title'] is! String) {
      throw const RhmApiException('Invalid conversation returned by RHM.');
    }
    return RhmConversation(
      id: value['id'] as String,
      title: value['title'] as String,
      projectName: value['project_name'] as String?,
      projectScopeInitialized: value['project_scope_initialized'] == true,
      createdAt: DateTime.tryParse(value['created_at']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(value['updated_at']?.toString() ?? ''),
    );
  }
}

class RhmConversationMessage {
  const RhmConversationMessage({
    required this.id,
    required this.conversationId,
    required this.role,
    required this.content,
    this.provider,
    this.model,
    this.createdAt,
  });

  final String id;
  final String conversationId;
  final String role;
  final String content;
  final String? provider;
  final String? model;
  final DateTime? createdAt;

  factory RhmConversationMessage.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! String ||
        value['conversation_id'] is! String ||
        value['role'] is! String ||
        value['content'] is! String) {
      throw const RhmApiException('Invalid conversation message returned by RHM.');
    }
    return RhmConversationMessage(
      id: value['id'] as String,
      conversationId: value['conversation_id'] as String,
      role: value['role'] as String,
      content: value['content'] as String,
      provider: value['provider'] as String?,
      model: value['model'] as String?,
      createdAt: DateTime.tryParse(value['created_at']?.toString() ?? ''),
    );
  }
}

class RhmConversationPage {
  const RhmConversationPage({
    required this.items,
    required this.hasMore,
    this.nextBefore,
  });

  final List<RhmConversationMessage> items;
  final bool hasMore;
  final String? nextBefore;
}

class RhmConversationTurn {
  const RhmConversationTurn({
    required this.userMessage,
    required this.assistantMessage,
    required this.replayed,
  });

  final RhmConversationMessage userMessage;
  final RhmConversationMessage assistantMessage;
  final bool replayed;

  factory RhmConversationTurn.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const RhmApiException('Invalid conversation turn returned by RHM.');
    }
    return RhmConversationTurn(
      userMessage: RhmConversationMessage.fromJson(value['user_message']),
      assistantMessage: RhmConversationMessage.fromJson(value['assistant_message']),
      replayed: value['replayed'] == true,
    );
  }
}

class RhmProject {
  const RhmProject({
    required this.id,
    required this.name,
    this.description,
    this.status = 'active',
  });

  final String id;
  final String name;
  final String? description;
  final String status;

  factory RhmProject.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! String ||
        value['name'] is! String) {
      throw const RhmApiException('Invalid project returned by RHM.');
    }
    return RhmProject(
      id: value['id'] as String,
      name: value['name'] as String,
      description: value['description'] as String?,
      status: value['status'] as String? ?? 'active',
    );
  }
}

class RhmDevice {
  const RhmDevice({
    required this.id,
    required this.name,
    required this.fingerprint,
    required this.status,
    this.lastSeenAt,
    this.inventory,
    this.inventoryUpdatedAt,
  });

  final String id;
  final String name;
  final String fingerprint;
  final String status;
  final DateTime? lastSeenAt;
  final Map<String, dynamic>? inventory;
  final DateTime? inventoryUpdatedAt;

  factory RhmDevice.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! String ||
        value['name'] is! String ||
        value['fingerprint'] is! String ||
        value['status'] is! String) {
      throw const RhmApiException('Invalid device returned by RHM.');
    }
    return RhmDevice(
      id: value['id'] as String,
      name: value['name'] as String,
      fingerprint: value['fingerprint'] as String,
      status: value['status'] as String,
      lastSeenAt: DateTime.tryParse(value['last_seen_at']?.toString() ?? ''),
      inventory: value['inventory'] is Map<String, dynamic>
          ? value['inventory'] as Map<String, dynamic>
          : null,
      inventoryUpdatedAt: DateTime.tryParse(
        value['inventory_updated_at']?.toString() ?? '',
      ),
    );
  }
}

class RhmAuditEvent {
  const RhmAuditEvent({
    required this.id,
    required this.eventType,
    required this.actor,
    required this.action,
    required this.entityType,
    this.entityId,
    this.createdAt,
    this.payload = const {},
  });

  final String id;
  final String eventType;
  final String actor;
  final String action;
  final String? entityType;
  final String? entityId;
  final DateTime? createdAt;
  final Map<String, dynamic> payload;

  factory RhmAuditEvent.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! String ||
        value['event_type'] is! String ||
        value['actor'] is! String ||
        value['action'] is! String ||
        (value['entity_type'] != null && value['entity_type'] is! String)) {
      throw const RhmApiException('Invalid audit event returned by RHM.');
    }
    return RhmAuditEvent(
      id: value['id'] as String,
      eventType: value['event_type'] as String,
      actor: value['actor'] as String,
      action: value['action'] as String,
      entityType: value['entity_type'] as String?,
      entityId: value['entity_id'] as String?,
      createdAt: DateTime.tryParse(value['created_at']?.toString() ?? ''),
      payload: value['payload'] is Map
          ? Map<String, dynamic>.from(value['payload'] as Map)
          : const {},
    );
  }
}

class RhmTask {
  const RhmTask({
    required this.id,
    required this.title,
    required this.status,
    required this.priority,
    this.description,
    this.projectId,
  });

  final String id;
  final String title;
  final String status;
  final String priority;
  final String? description;
  final String? projectId;

  factory RhmTask.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! String ||
        value['title'] is! String ||
        value['status'] is! String) {
      throw const RhmApiException('Invalid task returned by RHM.');
    }
    return RhmTask(
      id: value['id'] as String,
      title: value['title'] as String,
      status: value['status'] as String,
      priority: value['priority'] as String? ?? 'normal',
      description: value['description'] as String?,
      projectId: value['project_id'] as String?,
    );
  }
}

class RhmProjectPage {
  const RhmProjectPage({
    required this.items,
    required this.hasMore,
    this.nextBefore,
  });

  final List<RhmProject> items;
  final bool hasMore;
  final String? nextBefore;

  factory RhmProjectPage.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['items'] is! List ||
        value['has_more'] is! bool ||
        (value['next_before'] != null && value['next_before'] is! String) ||
        (value['has_more'] == true &&
            (value['next_before'] is! String ||
                (value['next_before'] as String).isEmpty))) {
      throw const RhmApiException('Invalid project page returned by RHM.');
    }
    return RhmProjectPage(
      items: (value['items'] as List).map(RhmProject.fromJson).toList(),
      hasMore: value['has_more'] as bool,
      nextBefore: value['next_before'] as String?,
    );
  }
}

class RhmTaskPage {
  const RhmTaskPage({
    required this.items,
    required this.hasMore,
    this.nextBefore,
  });

  final List<RhmTask> items;
  final bool hasMore;
  final String? nextBefore;

  factory RhmTaskPage.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['items'] is! List ||
        value['has_more'] is! bool ||
        (value['next_before'] != null && value['next_before'] is! String) ||
        (value['has_more'] == true &&
            (value['next_before'] is! String ||
                (value['next_before'] as String).isEmpty))) {
      throw const RhmApiException('Invalid task page returned by RHM.');
    }
    return RhmTaskPage(
      items: (value['items'] as List).map(RhmTask.fromJson).toList(),
      hasMore: value['has_more'] as bool,
      nextBefore: value['next_before'] as String?,
    );
  }
}

class RhmMemory {
  const RhmMemory({
    required this.id,
    required this.content,
    required this.kind,
    required this.importance,
    required this.confidence,
    this.source,
    this.projectId,
    this.createdAt,
    this.expiresAt,
  });

  final String id;
  final String content;
  final String kind;
  final double importance;
  final double confidence;
  final String? source;
  final String? projectId;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  factory RhmMemory.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! String ||
        value['content'] is! String ||
        value['kind'] is! String) {
      throw const RhmApiException('Invalid memory returned by RHM.');
    }
    return RhmMemory(
      id: value['id'] as String,
      content: value['content'] as String,
      kind: value['kind'] as String,
      importance: (value['importance'] as num?)?.toDouble() ?? 0.5,
      confidence: (value['confidence'] as num?)?.toDouble() ?? 0.5,
      source: value['source'] as String?,
      projectId: value['project_id'] as String?,
      createdAt: DateTime.tryParse(value['created_at']?.toString() ?? ''),
      expiresAt: DateTime.tryParse(value['expires_at']?.toString() ?? ''),
    );
  }
}

class RhmAgentReply {
  const RhmAgentReply({
    required this.content,
    required this.provider,
    required this.model,
    required this.toolCalls,
  });

  final String content;
  final String provider;
  final String model;
  final int toolCalls;

  factory RhmAgentReply.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['content'] is! String ||
        value['provider'] is! String ||
        value['model'] is! String) {
      throw const RhmApiException('Invalid agent response returned by RHM.');
    }
    return RhmAgentReply(
      content: value['content'] as String,
      provider: value['provider'] as String,
      model: value['model'] as String,
      toolCalls: value['tool_calls'] is int ? value['tool_calls'] as int : 0,
    );
  }
}

class RhmMcpServer {
  const RhmMcpServer({
    required this.id,
    required this.endpoint,
    required this.enabled,
    required this.approved,
    required this.allowedTools,
    required this.credentialConfigured,
  });

  final String id;
  final String endpoint;
  final bool enabled;
  final bool approved;
  final List<String> allowedTools;
  final bool credentialConfigured;

  bool get readyForDiscovery => enabled && approved && credentialConfigured;

  factory RhmMcpServer.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['server_id'] is! String ||
        value['endpoint'] is! String ||
        value['allowed_tools'] is! List) {
      throw const RhmApiException('استجابة خادم MCP غير صالحة.');
    }
    return RhmMcpServer(
      id: value['server_id'] as String,
      endpoint: value['endpoint'] as String,
      enabled: value['enabled'] == true,
      approved: value['approved'] == true,
      allowedTools: (value['allowed_tools'] as List).whereType<String>().toList(),
      credentialConfigured: value['credential_configured'] == true,
    );
  }
}

class RhmMcpTool {
  const RhmMcpTool({
    required this.name,
    required this.description,
    required this.inputSchema,
  });

  final String name;
  final String description;
  final Map<String, dynamic> inputSchema;

  factory RhmMcpTool.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['name'] is! String ||
        (value['input_schema'] != null && value['input_schema'] is! Map)) {
      throw const RhmApiException('بيانات أداة MCP غير صالحة.');
    }
    return RhmMcpTool(
      name: value['name'] as String,
      description: value['description'] as String? ?? '',
      inputSchema: value['input_schema'] is Map<String, dynamic>
          ? value['input_schema'] as Map<String, dynamic>
          : const <String, dynamic>{},
    );
  }
}

class RhmServerUpdateSnapshot {
  const RhmServerUpdateSnapshot({
    required this.autoUpdate,
    required this.intervalSeconds,
    required this.supervisorRunning,
    required this.runtime,
    this.frontend,
  });

  final bool autoUpdate;
  final int intervalSeconds;
  final bool supervisorRunning;
  final Map<String, dynamic> runtime;
  final Map<String, dynamic>? frontend;

  factory RhmServerUpdateSnapshot.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const RhmApiException('استجابة حالة تحديث السيرفر غير صالحة.');
    }
    final preferences = value['preferences'];
    final runtime = value['runtime'];
    final frontend = value['frontend'];
    if (preferences is! Map<String, dynamic> ||
        runtime is! Map<String, dynamic> ||
        (frontend != null && frontend is! Map<String, dynamic>)) {
      throw const RhmApiException('بيانات لوحة تحديث السيرفر غير مكتملة.');
    }
    return RhmServerUpdateSnapshot(
      autoUpdate: preferences['auto_update'] == true,
      intervalSeconds: preferences['interval_seconds'] is int
          ? preferences['interval_seconds'] as int
          : 300,
      supervisorRunning: value['supervisor_running'] == true,
      runtime: runtime,
      frontend: frontend is Map<String, dynamic> ? frontend : null,
    );
  }
}

class RhmServerUpdateEvent {
  const RhmServerUpdateEvent({
    required this.id,
    required this.state,
    required this.message,
    required this.createdAt,
    this.targetSha,
  });

  final String id;
  final String state;
  final String message;
  final DateTime? createdAt;
  final String? targetSha;

  factory RhmServerUpdateEvent.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! String ||
        value['state'] is! String ||
        value['message'] is! String) {
      throw const RhmApiException('حدث تحديث سيرفر غير صالح.');
    }
    return RhmServerUpdateEvent(
      id: value['id'] as String,
      state: value['state'] as String,
      message: value['message'] as String,
      createdAt: DateTime.tryParse(value['created_at']?.toString() ?? ''),
      targetSha: value['target_sha'] as String?,
    );
  }
}
