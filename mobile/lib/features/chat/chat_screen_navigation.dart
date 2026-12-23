part of 'chat_screen.dart';

extension _ChatScreenNavigation on _ChatScreenState {
  Future<void> _openWorkspace(String section, {bool closeDrawer = false}) async {
    if (closeDrawer) Navigator.pop(context);

    if (!isModuleAvailableInRuntime(
      section,
      embeddedAndroidRuntime: defaultTargetPlatform == TargetPlatform.android,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('هذه الوحدة لم تُدمج بعد في خادم Android المحلي.'),
        ),
      );
      return;
    }


    // Settings are a local application surface and must remain usable offline.
    if (section == 'settings') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RhmSettingsScreen(
            serverUrl: _activeServerUrl ?? _serverUrl.text,
            connectionReady: _connectionReady,
            providers: _providers,
            preferredProvider: _preferredProvider,
            preferredModel: _preferredModel,
            locale: _locale,
            offlineRecognition: _offlineRecognition,
            cloudFallbackEnabled: _cloudFallbackEnabled,
            themeMode: widget.themeMode,
            onThemeModeChanged: widget.onThemeModeChanged,
            onOpenConnectionSettings: _showConnectionSettings,
            onOpenAndroidRuntime: () => _openWorkspace('android-runtime'),
            onOpenVoiceDiagnostics: () => _openWorkspace('voice'),
            onOpenAudioLibrary: () => _openWorkspace('audio-library'),
            onOpenAppUpdates: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const RhmAppUpdateScreen(),
                ),
              );
            },
            onOpenDatabaseBackup: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => RhmDatabaseBackupScreen(
                    onRuntimeRecovered: _restoreEmbeddedConnection,
                  ),
                ),
              );
            },
            onRefreshProviders: _connectionReady ? _loadProviders : null,
            onConfigureCloudProviders: _showCloudProviderCredentials,
            onProviderChanged: (value) {
              _setState(() {
                _preferredProvider = value;
                _preferredModel = null;
              });
              _persistAppPreferences();
            },
            onModelChanged: (value) {
              _setState(() => _preferredModel = value);
              _persistAppPreferences();
            },
            onLocaleChanged: (value) {
              _setState(() => _locale = value);
              _persistAppPreferences();
            },
            onOfflineRecognitionChanged: (value) {
              _setState(() => _offlineRecognition = value);
              _persistAppPreferences();
            },
            onCloudFallbackChanged: _setCloudFallbackEnabled,
          ),
        ),
      );
      return;
    }

    if (section == 'android-runtime') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RhmAndroidRuntimeScreen(
            onServerStarted: _restoreEmbeddedConnection,
            onServerStopped: _handleEmbeddedServerStopped,
          ),
        ),
      );
      return;
    }

    // The local audio library is device-only and remains available offline.
    if (section == 'audio-library') {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const RhmAudioLibraryScreen()),
      );
      return;
    }

    final api = _api;
    if (api == null) {
      await _showConnectionSettings();
      return;
    }
    final Widget screen = switch (section) {
      'activity' => RhmActivityScreen(api: api),
      'agents' => RhmAgentsScreen(api: api),
      'files' => RhmFilesScreen(api: api),
      'projects' => RhmProjectsScreen(api: api),
      'tasks' => RhmTasksScreen(api: api),
      'memories' => RhmMemoriesScreen(api: api),
      'audit' => RhmAuditScreen(api: api),
      'devices' => RhmDevicesScreen(api: api),
      'control' => RhmControlCenterScreen(
          api: api,
          tts: _tts,
          speech: _speech,
          locale: _locale,
          preferredProvider: _preferredProvider,
          preferredModel: _preferredModel,
        ),
      'server-update' => RhmServerUpdateScreen(api: api),
      'mcp' => RhmMcpScreen(api: api),
      'notifications' => RhmNotificationsScreen(api: api),
      'voice' => RhmVoiceDiagnosticsScreen(
          tts: _tts,
          speech: _speech,
          locale: _locale,
        ),
      'agent' => RhmAgentScreen(
          api: api,
          preferredProvider: _preferredProvider,
          preferredModel: _preferredModel,
        ),
      _ => const SizedBox.shrink(),
    };
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => screen),
    );
  }

  Future<void> _showProjectScopePicker() async {
    final canChange = !_projectScopeInitialized && _pendingRequestId == null;
    String? draftSelection = _selectedProjectName;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('مشروع المحادثة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: draftSelection,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'سياق المشروع',
                  prefixIcon: Icon(Icons.folder_outlined),
                ),
                items: [
                  const DropdownMenuItem<String>(
                    value: null,
                    child: Text('بدون مشروع محدد'),
                  ),
                  ..._projects.map(
                    (project) => DropdownMenuItem<String>(
                      value: project.name,
                      child: Text(
                        project.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: canChange
                    ? (value) => setDialogState(() => draftSelection = value)
                    : null,
              ),
              if (!canChange) ...[
                const SizedBox(height: 12),
                const Text(
                  'تم تثبيت سياق هذه المحادثة بالفعل، ولا يمكن تغييره الآن.',
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إغلاق'),
            ),
            if (canChange)
              FilledButton(
                onPressed: () {
                  _setState(() => _selectedProjectName = draftSelection);
                  _scheduleComposerDraftSave(_prompt.text);
                  Navigator.pop(dialogContext);
                },
                child: const Text('حفظ'),
              ),
          ],
        ),
      ),
    );
  }

  bool _isNearLatest({double threshold = 120}) {
    if (!_scrollController.hasClients) return true;
    final position = _scrollController.position;
    return position.maxScrollExtent - position.pixels <= threshold;
  }

  void _scrollToLatest({bool force = false}) {
    if (!force && !_isNearLatest()) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  TextDirection _directionFor(String value) {
    if (value.trim().isEmpty) return TextDirection.rtl;
    return RegExp(r'[\u0600-\u06ff]').hasMatch(value)
        ? TextDirection.rtl
        : TextDirection.ltr;
  }

  String _modelOptionLabel(String modelId, RhmProviderInfo? provider) {
    if (provider == null) return modelId;
    for (final entry in provider.modelCatalog) {
      if (entry.modelId == modelId && entry.displayName != null) {
        return '${entry.displayName} · $modelId';
      }
    }
    return modelId;
  }

  String _providerFeatureLabel(String key) {
    switch (key) {
      case 'chat_completions':
        return 'المحادثة النصية';
      case 'streaming_sse':
        return 'البث التدريجي';
      case 'tool_call_dispatch':
        return 'استدعاء الأدوات';
      case 'structured_output':
        return 'الاستجابات المنظمة';
      case 'vision_inputs':
        return 'إدخال الصور';
      case 'embeddings':
        return 'التضمينات';
      case 'audio_input':
        return 'إدخال الصوت';
      case 'audio_output':
        return 'إخراج الصوت';
      default:
        return key;
    }
  }

  Widget _buildProviderCapabilitySummary(RhmProviderInfo provider) {
    final adapter = provider.adapter;
    if (adapter == null) return const SizedBox.shrink();
    final supported = adapter.features.entries
        .where((entry) => entry.value == 'implemented')
        .map((entry) => _providerFeatureLabel(entry.key))
        .toList(growable: false);
    final unavailable = adapter.features.entries
        .where((entry) => entry.value == 'not_implemented')
        .map((entry) => _providerFeatureLabel(entry.key))
        .toList(growable: false);
    final selectedModel = provider.modelCatalog.where(
      (entry) => entry.modelId == _preferredModel,
    );
    final selectedModelEntry = selectedModel.isEmpty ? null : selectedModel.first;
    final modelMetadataState = selectedModelEntry?.metadataState;
    final contextWindow = selectedModelEntry?.contextWindow;
    final maxOutputTokens = selectedModelEntry?.maxOutputTokens;
    final modelCapabilities = selectedModelEntry?.modelCapabilities;
    final inputModalities = modelCapabilities?['input_modalities'];
    final outputModalities = modelCapabilities?['output_modalities'];

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8, bottom: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'قدرات محول RHM',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          if (supported.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('متاح: ${supported.join('، ')}'),
          ],
          if (unavailable.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('غير مفعّل: ${unavailable.join('، ')}'),
          ],
          const SizedBox(height: 4),
          if (modelMetadataState == 'identifier_only')
            Text(
              'قدرات هذا النموذج وحدوده لم يتم التحقق منها بعد.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (modelMetadataState == 'provider_declared') ...[
            if (contextWindow != null)
              Text('نافذة السياق: $contextWindow token'),
            if (maxOutputTokens != null)
              Text('الحد الأقصى للإخراج: $maxOutputTokens token'),
            if (inputModalities is List && inputModalities.isNotEmpty)
              Text('المدخلات التي يعلنها المزود: ${inputModalities.join('، ')}'),
            if (outputModalities is List && outputModalities.isNotEmpty)
              Text('المخرجات التي يعلنها المزود: ${outputModalities.join('، ')}'),
            Text(
              'هذه بيانات يعلنها المزود للنموذج، ولا تعني أن كل هذه الوظائف مفعّلة في محول RHM.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (modelMetadataState == null)
            Text(
              'قدرات النموذج الفردي لا تُستنتج من اسم النموذج.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }

  Widget _buildSidebar() {
    final available = <RhmProviderInfo>[];
    final seenProviders = <String>{};
    for (final provider in _providers) {
      if (provider.configured &&
          provider.models.isNotEmpty &&
          seenProviders.add(provider.provider)) {
        available.add(provider);
      }
    }
    final selectedProvider = available.any(
      (provider) => provider.provider == _preferredProvider,
    )
        ? _preferredProvider
        : null;
    final selected = available.where(
      (provider) => provider.provider == selectedProvider,
    );
    final selectedProviderInfo = selected.isEmpty ? null : selected.first;
    final models = selected.isEmpty
        ? <String>[]
        : selected.first.models.toSet().toList(growable: false);
    final query = _conversationSearch.text.trim().toLowerCase();
    final visibleConversations = _conversations.where((conversation) {
      return query.isEmpty ||
          conversation.title.toLowerCase().contains(query);
    }).toList(growable: false);
    final tokens = Theme.of(context).extension<RhmUiTokens>()!;

    return Drawer(
      width: 320,
      child: SafeArea(
        child: Scrollbar(
          thumbVisibility: true,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'RHM',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: .3,
                              ),
                        ),
                        Text(
                          'مساعدك الشخصي',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: tokens.muted,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _newConversation();
                },
                icon: const Icon(Icons.add_rounded),
                label: const Text('محادثة جديدة'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  alignment: AlignmentDirectional.centerStart,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                'النموذج',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: selectedProvider,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'المزوّد'),
                items: [
                  const DropdownMenuItem<String>(
                    value: null,
                    child: Text('تلقائي حسب الخادم'),
                  ),
                  ...available.map(
                    (provider) => DropdownMenuItem<String>(
                      value: provider.provider,
                      child: Text(
                        provider.displayName ??
                            (provider.provider == 'gemini'
                                ? 'Google Gemini'
                                : provider.provider == 'ollama'
                                    ? 'Ollama محلي'
                                    : provider.provider),
                      ),
                    ),
                  ),
                ],
                onChanged: (value) {
                  _setState(() {
                    _preferredProvider = value;
                    _preferredModel = null;
                  });
                  _persistAppPreferences();
                },
              ),
              if (selectedProviderInfo?.adapter != null)
                _buildProviderCapabilitySummary(selectedProviderInfo!),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: models.contains(_preferredModel)
                    ? _preferredModel
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'النموذج'),
                items: [
                  const DropdownMenuItem<String>(
                    value: null,
                    child: Text('اختيار تلقائي'),
                  ),
                  ...models.map(
                    (model) => DropdownMenuItem<String>(
                      value: model,
                      child: Text(
                        _modelOptionLabel(model, selectedProviderInfo),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: selectedProvider == null
                    ? null
                    : (value) {
                        _setState(() => _preferredModel = value);
                        _persistAppPreferences();
                      },
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: _api == null || _loadingProviders
                    ? null
                    : _loadProviders,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(
                  _loadingProviders ? 'جارٍ التحديث…' : 'تحديث النماذج',
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(RhmDesignTokens.minimumTouchTarget),
                ),
              ),
              const SizedBox(height: 18),
              Divider(color: tokens.border),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'المحادثات الأخيرة',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'تحديث سجل المحادثات',
                    onPressed: _loadingConversations
                        ? null
                        : _refreshConversationList,
                    icon: _loadingConversations
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              TextField(
                controller: _conversationSearch,
                onChanged: (_) => _setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'ابحث في عناوين المحادثات',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _conversationSearch.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'مسح البحث',
                          onPressed: () {
                            _conversationSearch.clear();
                            _setState(() {});
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
              const SizedBox(height: 8),
              if (_loadingConversations && _conversations.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (visibleConversations.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text(
                    _conversations.isEmpty
                        ? 'ستظهر محادثاتك المحفوظة هنا.'
                        : 'لا توجد محادثات تطابق البحث.',
                    style: TextStyle(color: tokens.muted),
                    textAlign: TextAlign.center,
                  ),
                )
              else
                ...visibleConversations.map(
                  (conversation) => ListTile(
                    dense: true,
                    minLeadingWidth: 24,
                    leading: const Icon(Icons.chat_bubble_outline_rounded),
                    title: Text(
                      conversation.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: conversation.id == _conversationId
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                    selected: conversation.id == _conversationId,
                    selectedTileColor: tokens.accentSoft,
                    onTap: () {
                      Navigator.pop(context);
                      _openConversation(conversation);
                    },
                    trailing: PopupMenuButton<String>(
                      tooltip: 'خيارات المحادثة',
                      onSelected: (value) {
                        if (value == 'rename') _renameConversation(conversation);
                        if (value == 'delete') _deleteConversation(conversation);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'rename',
                          child: Text('إعادة تسمية'),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text('حذف المحادثة'),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConnectionRequiredScreen(String destination) => Scaffold(
        appBar: AppBar(title: Text(destination)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.link_off_rounded,
                  size: 42,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 14),
                const Text(
                  'اتصل بخادم RHM لفتح هذه المساحة.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _showConnectionSettings,
                  icon: const Icon(Icons.settings_ethernet_rounded),
                  label: const Text('إعداد الاتصال'),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _hubTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) =>
      Card(
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          minVerticalPadding: 12,
          leading: CircleAvatar(
            backgroundColor: Theme.of(context).extension<RhmUiTokens>()!.accentSoft,
            child: Icon(icon, color: Theme.of(context).colorScheme.primary),
          ),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_left_rounded),
          onTap: onTap,
        ),
      );

  Widget _buildActivityTab() {
    if (!shouldShowMoreServerModules(
      hasApiClient: _api != null,
      connectionReady: _connectionReady,
    )) {
      return _buildConnectionRequiredScreen('النشاط');
    }
    final embeddedRuntime = defaultTargetPlatform == TargetPlatform.android;
    return Scaffold(
      appBar: AppBar(title: const Text('النشاط')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'تابع العمل والتنبيهات والأحداث المهمة في RHM.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          _hubTile(
            icon: Icons.checklist_rounded,
            title: 'المهام',
            subtitle: 'المهام المفتوحة وحالات التنفيذ والأولويات',
            onTap: () => _openWorkspace('tasks'),
          ),
          if (isModuleAvailableInRuntime(
            'notifications',
            embeddedAndroidRuntime: embeddedRuntime,
          ))
            _hubTile(
              icon: Icons.notifications_active_outlined,
              title: 'الإشعارات',
              subtitle: 'تحديثات المحادثات والمهام والنظام',
              onTap: () => _openWorkspace('notifications'),
            ),
          if (isModuleAvailableInRuntime(
            'audit',
            embeddedAndroidRuntime: embeddedRuntime,
          ))
            _hubTile(
              icon: Icons.receipt_long_outlined,
              title: 'سجل التدقيق',
              subtitle: 'الأحداث والعمليات المسجلة في RHM',
              onTap: () => _openWorkspace('audit'),
            ),
        ],
      ),
    );
  }

  Widget _buildMoreTab() {
    final showServerModules = shouldShowMoreServerModules(
      hasApiClient: _api != null,
      connectionReady: _connectionReady,
    );
    final embeddedRuntime = defaultTargetPlatform == TargetPlatform.android;
    return Scaffold(
      appBar: AppBar(title: const Text('المزيد')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!showServerModules)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  'بعض وحدات RHM تحتاج إلى اتصال بالخادم. يمكنك فتح الإعدادات حتى عندما يكون الخادم متوقفًا.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          _hubTile(
            icon: Icons.folder_open_outlined,
            title: 'سياق مشروع المحادثة',
            subtitle: _selectedProjectName == null
                ? 'لا يوجد مشروع محدد للمحادثات الجديدة'
                : 'المشروع المحدد: $_selectedProjectName',
            onTap: _showProjectScopePicker,
          ),
          _hubTile(
            icon: Icons.settings_outlined,
            title: 'إعدادات RHM',
            subtitle: 'الاتصال والمزوّد والصوت والتحديثات',
            onTap: () => _openWorkspace('settings'),
          ),
          _hubTile(
            icon: Icons.library_music_outlined,
            title: 'مكتبة التسجيلات الصوتية',
            subtitle: 'تسجيل صوتي محلي وتشغيل التسجيلات وإدارتها',
            onTap: () => _openWorkspace('audio-library'),
          ),
          if (showServerModules &&
              isModuleAvailableInRuntime(
                'activity',
                embeddedAndroidRuntime: embeddedRuntime,
              ))
            _hubTile(
              icon: Icons.history,
              title: 'سجل النشاط',
              subtitle: 'تغييرات المشاريع والمهام والذاكرة',
              onTap: () => _openWorkspace('activity'),
            ),
          if (showServerModules &&
              isModuleAvailableInRuntime(
                'memories',
                embeddedAndroidRuntime: embeddedRuntime,
              ))
            _hubTile(
              icon: Icons.psychology_outlined,
              title: 'الذاكرة',
              subtitle: 'استعراض الذكريات والبحث وإدارتها',
              onTap: () => _openWorkspace('memories'),
            ),
          if (showServerModules &&
              isModuleAvailableInRuntime(
                'agents',
                embeddedAndroidRuntime: embeddedRuntime,
              ))
            _hubTile(
              icon: Icons.smart_toy_outlined,
              title: 'الوكلاء والموافقات',
              subtitle: 'ملفات الوكلاء والخطط والموافقات المحفوظة',
              onTap: () => _openWorkspace('agents'),
            ),
          if (showServerModules &&
              isModuleAvailableInRuntime(
                'files',
                embeddedAndroidRuntime: embeddedRuntime,
              ))
            _hubTile(
              icon: Icons.folder_open_outlined,
              title: 'الملفات المحلية',
              subtitle: 'رفع وحفظ واستعراض الملفات داخل الهاتف',
              onTap: () => _openWorkspace('files'),
            ),
          if (showServerModules &&
              isModuleAvailableInRuntime(
                'agent',
                embeddedAndroidRuntime: embeddedRuntime,
              ))
            _hubTile(
              icon: Icons.smart_toy_outlined,
              title: 'وكيل RHM والأدوات',
              subtitle: 'تشغيل الوكيل ومراجعة الأدوات المسموح بها',
              onTap: () => _openWorkspace('agent'),
            ),
          if (showServerModules &&
              isModuleAvailableInRuntime(
                'devices',
                embeddedAndroidRuntime: embeddedRuntime,
              ))
            _hubTile(
              icon: Icons.devices_other_outlined,
              title: 'الأجهزة',
              subtitle: 'الأجهزة المسجلة وحالة اتصالها',
              onTap: () => _openWorkspace('devices'),
            ),
          if (showServerModules &&
              isModuleAvailableInRuntime(
                'mcp',
                embeddedAndroidRuntime: embeddedRuntime,
              ))
            _hubTile(
              icon: Icons.hub_outlined,
              title: 'تكاملات MCP',
              subtitle: 'خوادم MCP والأدوات المعتمدة والقراءة فقط',
              onTap: () => _openWorkspace('mcp'),
            ),
          if (showServerModules &&
              isModuleAvailableInRuntime(
                'control',
                embeddedAndroidRuntime: embeddedRuntime,
              ))
            _hubTile(
              icon: Icons.tune_rounded,
              title: 'مركز التحكم',
              subtitle: 'حالة النظام والتطبيقات والوحدات',
              onTap: () => _openWorkspace('control'),
            ),
          if (showServerModules &&
              isModuleAvailableInRuntime(
                'server-update',
                embeddedAndroidRuntime: embeddedRuntime,
              ))
            _hubTile(
              icon: Icons.system_update_alt_rounded,
              title: 'تحديثات الخادم',
              subtitle: 'حالة الخادم والتحديثات',
              onTap: () => _openWorkspace('server-update'),
            ),
          if (isModuleAvailableInRuntime(
            'voice',
            embeddedAndroidRuntime: embeddedRuntime,
          ))
            _hubTile(
              icon: Icons.graphic_eq_rounded,
              title: 'تشخيص الصوت',
              subtitle: 'محركات النطق والميكروفون واللغات',
              onTap: () => _openWorkspace('voice'),
            ),
        ],
      ),
    );
  }
}
