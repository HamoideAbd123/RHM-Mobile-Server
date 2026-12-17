part of 'chat_screen.dart';

extension _ChatScreenConnection on _ChatScreenState {
  Future<void> _bootstrap() async {
    // The embedded Android server is started by _restoreConnection below.
    // This target path deliberately has no Termux/PRoot prerequisite.
    await Future.wait<void>([
      _restoreAppPreferences(),
      _restoreComposerDraft(),
    ]);
    if (!mounted) return;
    await _restoreConnection();
  }

  Future<void> _restoreEmbeddedConnection() async {
    RhmApiClient? candidate;
    try {
      final status = await RhmEmbeddedPythonProbe.startServer();
      await _applyStoredCloudCredentials();
      candidate = await RhmEmbeddedPythonProbe.createApiClient();
      await candidate.checkConnection(timeout: const Duration(seconds: 8));
      if (!mounted) {
        candidate.close();
        return;
      }

      final previous = _api;
      _api = candidate;
      candidate = null;
      previous?.close();
      final url = status['baseUrl']?.toString() ?? 'http://127.0.0.1:8765';
      _activeServerUrl = url;
      _serverUrl.text = url;
      _setState(() {
        _connectionReady = true;
        _status = 'خادم RHM المضمّن يعمل محلياً على هذا الهاتف.';
        _error = null;
      });

      await Future.wait<void>([
        _loadProviders(),
        _loadProjects().then((_) => _restoreConversation()),
      ]);
      if (mounted) {
        _setState(() {
          _connectionReady = true;
          _status = 'الاتصال المحلي وطبقة SQLite جاهزان.';
          _error = null;
        });
      }
    } catch (_) {
      candidate?.close();
      if (!mounted) return;
      _setState(() {
        _connectionReady = false;
        _status = 'تعذر تشغيل خادم RHM المحلي. تحقق من إعداد Android ثم أعد المحاولة.';
        _error = 'لم يتمكن التطبيق من تشغيل FastAPI أو إنشاء اتصال محلي موثّق.';
      });
    }
  }


  Future<void> _handleEmbeddedServerStopped() async {
    final previous = _api;
    _api = null;
    _activeServerUrl = null;
    if (mounted) {
      _setState(() {
        _connectionReady = false;
        _status = 'تم إيقاف خادم RHM المحلي.';
        _error = null;
      });
    }
    previous?.close();
  }

  Future<List<Map<String, String>>> _readDynamicProviderMetadata() async {
    final raw = await _ChatScreenState._storage.read(
      key: _ChatScreenState._dynamicProviderProfilesStorageKey,
    );
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((entry) => Map<String, String>.from(entry))
          .where((entry) =>
              entry['provider_id'] != null &&
              entry['display_name'] != null &&
              entry['base_url'] != null &&
              entry['protocol'] == 'openai_compatible')
          .toList(growable: false);
    } catch (_) {
      // Keep encrypted records untouched if a previous version wrote malformed
      // metadata. A settings repair must never erase credentials implicitly.
      return const [];
    }
  }

  Future<List<Map<String, String>>> _runtimeDynamicProviderProfiles(
    List<Map<String, String>> metadata,
  ) async {
    final profiles = <Map<String, String>>[];
    for (final entry in metadata) {
      final id = entry['provider_id'];
      if (id == null) continue;
      final secret = await _ChatScreenState._storage.read(
        key: _ChatScreenState._dynamicProviderKeyPrefix + id,
      );
      if (secret == null || secret.isEmpty) continue;
      profiles.add({...entry, 'api_key': secret});
    }
    return profiles;
  }

  Future<void> _applyStoredCloudCredentials() async {
    final values = await Future.wait<String?>([
      _ChatScreenState._storage.read(key: _ChatScreenState._geminiApiKeyStorageKey),
      _ChatScreenState._storage.read(key: _ChatScreenState._deepseekApiKeyStorageKey),
      _ChatScreenState._storage.read(key: _ChatScreenState._openaiApiKeyStorageKey),
    ]);
    await RhmEmbeddedPythonProbe.configureCloudProviders({
      'gemini': values[0] ?? '',
      'deepseek': values[1] ?? '',
      'openai': values[2] ?? '',
    });
    final metadata = await _readDynamicProviderMetadata();
    final profiles = await _runtimeDynamicProviderProfiles(metadata);
    await RhmEmbeddedPythonProbe.configureDynamicProviders(profiles);
  }

  String _providerValidationMessage(RhmProviderInfo? provider) {
    if (provider == null) return 'لم يتعرف RHM على المزوّد المحدد.';
    switch (provider.status) {
      case 'error':
        switch (provider.error) {
          case 'authentication_or_permission':
            return 'المفتاح غير صالح أو لا يملك صلاحية الوصول إلى نماذج الدردشة.';
          case 'rate_limited':
            return 'وصل المزوّد إلى حد الطلبات. انتظر قليلاً ثم أعد المحاولة.';
          case 'provider_server_error':
            return 'خدمة المزوّد تواجه عطلاً مؤقتاً.';
          case 'http_error':
            return 'رفض المزوّد الطلب. تحقق من عنوان API وإعدادات الحساب.';
          default:
            return 'تعذر التحقق من المفتاح أو جلب قائمة النماذج.';
        }
      case 'timeout':
        return 'انتهت مهلة الاتصال بالمزوّد. تحقق من الإنترنت ثم أعد المحاولة.';
      case 'unavailable':
        return 'المزوّد غير متاح حالياً. تحقق من اتصال الإنترنت.';
      case 'no_models':
        return 'المفتاح مقبول، لكن لم يتم العثور على نماذج دردشة متاحة.';
      case 'not_configured':
        return 'لم يتم إعداد مفتاح لهذا المزوّد.';
      default:
        return 'لم يتم تأكيد صلاحية المفتاح أو لم يعرض المزوّد نماذج دردشة.';
    }
  }

  Future<RhmProviderInfo> _validateConfiguredProvider(String providerId) async {
    final api = _api;
    if (api == null || !_connectionReady) {
      throw const RhmApiException('اتصل بخادم RHM المحلي أولاً.');
    }
    final providers = await api.getProviders();
    for (final provider in providers) {
      if (provider.provider == providerId) {
        if (provider.status != 'available' || provider.models.isEmpty) {
          throw RhmApiException(_providerValidationMessage(provider));
        }
        return provider;
      }
    }
    throw const RhmApiException('لم يظهر المزوّد في سجل مزوّدي RHM.');
  }

  Future<void> _showCloudProviderCredentials() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    if (!_connectionReady || _api == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('شغّل خادم RHM المحلي أولاً.')),
      );
      return;
    }

    final keyController = TextEditingController();
    final nameController = TextEditingController();
    final urlController = TextEditingController();
    var selectedType = 'auto';
    var dialogError = '';
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('إضافة مزوّد ذكاء اصطناعي'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'أدخل مفتاح API. سيحاول RHM التعرف على المزوّد، ثم يتحقق من المفتاح ويكتشف نماذج الدردشة قبل حفظه.',
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: keyController,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'API Key',
                    hintText: 'ألصق المفتاح هنا',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedType,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'المزوّد',
                    helperText: 'يمكن التعرف على Gemini (AIza) وبعض مفاتيح OpenAI (sk-proj-). مفاتيح sk- العامة تحتاج اختياراً يدوياً.',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'auto', child: Text('تعرّف تلقائي')),
                    DropdownMenuItem(value: 'gemini', child: Text('Google Gemini')),
                    DropdownMenuItem(value: 'openai', child: Text('OpenAI')),
                    DropdownMenuItem(value: 'deepseek', child: Text('DeepSeek')),
                    DropdownMenuItem(value: 'custom', child: Text('مزوّد مخصص متوافق مع OpenAI')),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setDialogState(() {
                      selectedType = value;
                      dialogError = '';
                    });
                  },
                ),
                if (selectedType == 'custom') ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(labelText: 'اسم المزوّد'),
                    textCapitalization: TextCapitalization.words,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: urlController,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Base URL',
                      hintText: 'https://api.example.com/v1',
                    ),
                  ),
                ],
                if (dialogError.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    dialogError,
                    style: TextStyle(color: Theme.of(dialogContext).colorScheme.error),
                  ),
                ],
                const SizedBox(height: 10),
                const Text(
                  'المفتاح لا يُرسل إلى مزوّد غير الذي تختاره. لا تُخزّن المفاتيح في SQLite أو سجلات RHM.',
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
                final key = keyController.text.trim();
                if (key.length < 8 || key.length > 4096) {
                  setDialogState(() => dialogError = 'تحقق من طول مفتاح API.');
                  return;
                }
                if (selectedType == 'auto' &&
                    !key.startsWith('AIza') &&
                    !key.startsWith('sk-proj-')) {
                  setDialogState(() => dialogError =
                      'لم يمكن تحديد المزوّد بثقة. اختر OpenAI أو DeepSeek أو المزوّد المناسب.');
                  return;
                }
                if (selectedType == 'custom' &&
                    (nameController.text.trim().length < 2 ||
                        urlController.text.trim().isEmpty)) {
                  setDialogState(() => dialogError = 'أدخل اسم المزوّد وBase URL صالحاً.');
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('تحقق وأضف'),
            ),
          ],
        ),
      ),
    );

    try {
      if (saved != true) return;
      final apiKey = keyController.text.trim();
      final providerType = selectedType == 'auto'
          ? (apiKey.startsWith('AIza') ? 'gemini' : 'openai')
          : selectedType;

      if (providerType == 'custom') {
        final metadata = await _readDynamicProviderMetadata();
        if (metadata.length >= 8) {
          throw const RhmApiException(
            'وصلت إلى الحد الأقصى للمزوّدين المخصصين (8).',
          );
        }
        final providerId = 'custom_${const Uuid().v4().replaceAll('-', '')}';
        final newMetadata = <String, String>{
          'provider_id': providerId,
          'display_name': nameController.text.trim(),
          'base_url': urlController.text.trim(),
          'protocol': 'openai_compatible',
        };
        final nextMetadata = [...metadata, newMetadata];
        final previousRuntime = await _runtimeDynamicProviderProfiles(metadata);
        final nextRuntime = [
          ...previousRuntime,
          {...newMetadata, 'api_key': apiKey},
        ];
        await RhmEmbeddedPythonProbe.configureDynamicProviders(nextRuntime);
        var credentialPersisted = false;
        try {
          final discovered = await _validateConfiguredProvider(providerId);
          await _ChatScreenState._storage.write(
            key: _ChatScreenState._dynamicProviderKeyPrefix + providerId,
            value: apiKey,
          );
          await _ChatScreenState._storage.write(
            key: _ChatScreenState._dynamicProviderProfilesStorageKey,
            value: jsonEncode(nextMetadata),
          );
          credentialPersisted = true;
          await _loadProviders();
          _setState(() {
            _preferredProvider = providerId;
            _preferredModel = discovered.models.first;
          });
          await _persistAppPreferences();
        } catch (_) {
          if (!credentialPersisted) {
            await _ChatScreenState._storage.delete(
              key: _ChatScreenState._dynamicProviderKeyPrefix + providerId,
            );
            await _ChatScreenState._storage.write(
              key: _ChatScreenState._dynamicProviderProfilesStorageKey,
              value: jsonEncode(metadata),
            );
            await RhmEmbeddedPythonProbe.configureDynamicProviders(previousRuntime);
          }
          rethrow;
        }
      } else {
        final storageKeys = <String, String>{
          'gemini': _ChatScreenState._geminiApiKeyStorageKey,
          'deepseek': _ChatScreenState._deepseekApiKeyStorageKey,
          'openai': _ChatScreenState._openaiApiKeyStorageKey,
        };
        final previousValues = await Future.wait<String?>([
          _ChatScreenState._storage.read(key: storageKeys['gemini']!),
          _ChatScreenState._storage.read(key: storageKeys['deepseek']!),
          _ChatScreenState._storage.read(key: storageKeys['openai']!),
        ]);
        final updatedValues = <String, String>{
          'gemini': previousValues[0] ?? '',
          'deepseek': previousValues[1] ?? '',
          'openai': previousValues[2] ?? '',
        }..[providerType] = apiKey;
        final oldValues = <String, String>{
          'gemini': previousValues[0] ?? '',
          'deepseek': previousValues[1] ?? '',
          'openai': previousValues[2] ?? '',
        };
        await RhmEmbeddedPythonProbe.configureCloudProviders(updatedValues);
        var credentialPersisted = false;
        try {
          final discovered = await _validateConfiguredProvider(providerType);
          await _ChatScreenState._storage.write(
            key: storageKeys[providerType]!,
            value: apiKey,
          );
          credentialPersisted = true;
          await _loadProviders();
          _setState(() {
            _preferredProvider = providerType;
            _preferredModel = discovered.models.first;
          });
          await _persistAppPreferences();
        } catch (_) {
          if (!credentialPersisted) {
            await RhmEmbeddedPythonProbe.configureCloudProviders(oldValues);
          }
          rethrow;
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم التحقق من المزوّد وحفظه وإضافته إلى الدردشة.')),
        );
      }
    } catch (error) {
      if (mounted) {
        final message = error is RhmApiException
            ? error.message
            : 'تعذر إضافة المزوّد. لم يُحفظ المفتاح ولم يُعرض في رسالة الخطأ.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    } finally {
      keyController.dispose();
      nameController.dispose();
      urlController.dispose();
    }
  }

  Future<void> _restoreConnection() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      await _restoreEmbeddedConnection();
      return;
    }
    String? savedUrl;
    String? token;
    String? deviceAccessToken;
    String? deviceRefreshToken;
    try {
      final credentials = await Future.wait<String?>([
        _ChatScreenState._storage.read(key: _ChatScreenState._serverKey),
        _ChatScreenState._storage.read(key: _ChatScreenState._tokenKey),
        _ChatScreenState._storage.read(key: _ChatScreenState._deviceAccessTokenKey),
        _ChatScreenState._storage.read(key: _ChatScreenState._deviceRefreshTokenKey),
      ]);
      savedUrl = credentials[0];
      token = credentials[1];
      deviceAccessToken = credentials[2];
      deviceRefreshToken = credentials[3];
    } catch (_) {
      // Never erase credentials as a side effect of a read/decryption error.
      // Keep the user on the chat screen and surface a recoverable warning.
      if (!mounted) return;
      _setState(() {
        _status = 'تعذر قراءة بيانات الاتصال من التخزين الآمن. لم تُحذف بياناتك؛ أعد تشغيل التطبيق والهاتف ثم أعد المحاولة.';
        _error = 'تعذر الوصول إلى رمز RHM المحفوظ.';
      });
      return;
    }

    if (!mounted) return;
    final url = savedUrl?.trim().isNotEmpty == true
        ? savedUrl!.trim()
        : RhmApiClient.defaultServerUrl;
    _serverUrl.text = url;
    final effectiveToken = deviceAccessToken ?? token;
    if ((effectiveToken == null || effectiveToken.trim().isEmpty) &&
        (deviceRefreshToken == null || deviceRefreshToken.isEmpty)) {
      _setState(() {
        _status = 'عنوان الخادم محفوظ. يمكنك ربط هذا الهاتف بموافقة المالك دون إدخال الرمز الرئيسي.';
      });
      return;
    }

    final api = RhmApiClient(
      serverUrl: url,
      token: effectiveToken,
      refreshToken: deviceRefreshToken,
      onCredentialsRotated: _persistDeviceCredentials,
      onCredentialsInvalidated: _clearDeviceSessionCredentials,
    );
    if (!mounted) {
      api.close();
      return;
    }
    _setState(() {
      _api = api;
      _activeServerUrl = url;
      _serverUrl.text = url;
      _status = 'تم استعادة إعداد الاتصال المحفوظ.';
      _error = null;
    });

    try {
      // Termux starts asynchronously. Retry transient startup failures for a bounded
      // window, but do not hide credential/authorization errors behind repeated waits.
      RhmApiException? lastStartupError;
      for (var attempt = 0; attempt < 10; attempt++) {
        try {
          await api.checkConnection(timeout: const Duration(seconds: 1));
          lastStartupError = null;
          break;
        } on RhmApiException catch (error) {
          lastStartupError = error;
          final authorizationFailure =
              error.message.contains('HTTP 401') ||
              error.message.contains('HTTP 403') ||
              error.message.contains('أعد ربط الهاتف') ||
              error.message.contains('بيانات اعتماد');
          if (authorizationFailure || attempt == 9) rethrow;
          if (mounted) {
            _setState(() {
              _status = 'Backend قيد التشغيل؛ ننتظر جاهزية FastAPI (${attempt + 1}/10)…';
              _error = null;
            });
          }
          await Future<void>.delayed(const Duration(seconds: 2));
        }
      }
      if (lastStartupError != null) throw lastStartupError;
      if (!mounted) return;

      // The first usable chat frame must not wait for notification bookkeeping,
      // credential cleanup, or optional background-session provisioning.
      _setState(() => _connectionReady = true);
      unawaited(_clearAndroidHealthToken().catchError((Object error) {
        debugPrint('RHM health-token cleanup deferred: $error');
      }));
      if (deviceRefreshToken != null) {
        unawaited(_ensureBackgroundSession(api));
      }
      unawaited(RhmServerUpdateNotifications.instance.prime(api));

      // Provider discovery is independent of the workspace and conversation
      // restore. Keep project-before-conversation ordering to preserve scope.
      await Future.wait<void>([
        _loadProviders(),
        _loadProjects().then((_) => _restoreConversation()),
      ]);
      if (mounted) {
        _setState(() {
          _connectionReady = true;
          _status = 'اتصال محلي بخادم RHM جاهز.';
          _error = null;
        });
      }
    } on RhmApiException catch (error) {
      if (mounted) {
        _setState(() {
          _connectionReady = false;
          _status = 'تم استعادة بيانات الاتصال، لكن الخادم لم يقبل الاتصال حاليًا.';
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        _setState(() {
          _connectionReady = false;
          _status = 'الخادم غير متاح حاليًا؛ بيانات الاتصال ما زالت محفوظة.';
          _error = null;
        });
      }
    }
  }

  Future<void> _verifyConnection() async {
    final api = _api;
    if (api == null || _checkingConnection) {
      if (api == null && mounted) {
        _setState(() {
          _connectionReady = false;
          _status = 'أدخل إعدادات الاتصال أولًا.';
        });
      }
      return;
    }

    _setState(() {
      _checkingConnection = true;
      _error = null;
      _status = 'جارٍ اختبار الاتصال بخادم RHM…';
    });
    try {
      await api.checkConnection();
      await _clearAndroidHealthToken();
      final refreshToken = await _ChatScreenState._storage.read(
        key: _ChatScreenState._deviceRefreshTokenKey,
      );
      if (refreshToken != null) await _ensureBackgroundSession(api);
      if (!mounted) return;
      _setState(() {
        _connectionReady = true;
        _status = 'الاتصال بخادم RHM يعمل بصورة سليمة.';
        _error = null;
      });
      await _loadProviders();
      await _loadProjects();
    } on RhmApiException catch (error) {
      if (!mounted) return;
      _setState(() {
        _connectionReady = false;
        _status = 'فشل اختبار الاتصال. إعداداتك المحفوظة لم تُحذف.';
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      _setState(() {
        _connectionReady = false;
        _status = 'تعذر اختبار الاتصال. إعداداتك المحفوظة لم تُحذف.';
        _error = 'تحقق من تشغيل خادم RHM على ${_activeServerUrl ?? 'العنوان المحلي المحفوظ'}.';
      });
    } finally {
      if (mounted) _setState(() => _checkingConnection = false);
    }
  }

  Future<void> _showConnectionSettings() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('الخادم المحلي المضمّن'),
          content: const Text(
            'يعمل خادم RHM داخل تطبيق Android على 127.0.0.1:8765 ويستخدم SQLite في مساحة التطبيق الخاصة. لا يحتاج هذا الاتصال إلى Termux أو عنوان خادم خارجي.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إغلاق'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                _restoreConnection();
              },
              child: const Text('إعادة الاتصال'),
            ),
          ],
        ),
      );
      return;
    }
    _token.clear();
    _error = null;
    final connected = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('الاتصال بخادم RHM'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _serverUrl,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'عنوان خادم RHM',
                    hintText: 'http://127.0.0.1:8000',
                  ),
                ),
                TextField(
                  controller: _token,
                  obscureText: true,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'رمز الوصول الرئيسي (للاتصال السابق)',
                    helperText: 'يمكنك استخدام الربط الآمن دون إدخال هذا الرمز.',
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'للاتصال على هذا الهاتف استخدم http://127.0.0.1:8000. يمكنك إبقاء طريقة الرمز القديمة أو اختيار الربط الآمن بموافقة المالك للحصول على اعتماد خاص بهذا الجهاز.',
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _error!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _busy ? null : () async {
                final requestedUrl = _serverUrl.text.trim();
                try {
                  final paired = await showDialog<bool>(
                    context: context,
                    builder: (_) => RhmDevicePairingDialog(
                      serverUrl: requestedUrl,
                      onPaired: _savePairedDeviceCredentials,
                    ),
                  );
                  if (paired == true && context.mounted) {
                    Navigator.pop(context, true);
                  }
                } catch (_) {
                  if (context.mounted) {
                    setDialogState(() => _error = 'تعذر بدء ربط الجهاز. تحقق من عنوان الخادم.');
                  }
                }
              },
              child: const Text('ربط آمن دون الرمز الرئيسي'),
            ),
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: _busy ? null : () => _connect(context, setDialogState),
              child: Text(_busy ? 'جارٍ التحقق…' : 'تحقق واتصل'),
            ),
          ],
        ),
      ),
    );
    if (mounted) _token.clear();
    if (connected == false && mounted && _api == null) {
      _setState(() => _status = 'لم يتم الاتصال. يمكنك الكتابة بعد إعداد الخادم.');
    }
  }

  Future<void> _connect(
    BuildContext dialogContext,
    void Function(void Function()) setDialogState,
  ) async {
    var connected = false;
    setDialogState(() {
      _busy = true;
      _error = null;
    });
    _setState(() {
      _busy = true;
      _error = null;
    });

    RhmApiClient? candidate;
    try {
      final requestedUrl = _serverUrl.text.trim();
      final enteredToken = _token.text.trim();
      final reuseSavedToken = enteredToken.isEmpty &&
          _api != null &&
          _activeServerUrl == requestedUrl;

      if (reuseSavedToken) {
        // Verify the existing authenticated client; never ask for the
        // already-saved token merely because settings were opened.
        await _api!.checkConnection();
      } else {
        if (enteredToken.isEmpty) {
          throw const RhmApiException(
            'لا يوجد رمز محفوظ لهذا العنوان. أدخل رمز الوصول مرة واحدة لإكمال الاتصال.',
          );
        }
        candidate = RhmApiClient(
          serverUrl: requestedUrl,
          token: enteredToken,
        );
        await candidate.checkConnection();
        if (!mounted || !dialogContext.mounted) return;

        // Store only after the server has accepted the token.
        await _ChatScreenState._storage.write(key: _ChatScreenState._serverKey, value: requestedUrl);
        await _ChatScreenState._storage.write(key: _ChatScreenState._tokenKey, value: enteredToken);
        for (final key in [
          _ChatScreenState._deviceAccessTokenKey,
          _ChatScreenState._deviceRefreshTokenKey,
          'rhm_device_worker_access_token',
          'rhm_device_worker_refresh_token',
        ]) {
          await _ChatScreenState._storage.delete(key: key);
        }
        await _clearAndroidHealthToken();
        final previous = _api;
        _api = candidate;
        _activeServerUrl = requestedUrl;
        candidate = null;
        previous?.close();
      }

      if (!mounted || !dialogContext.mounted) return;
      _token.clear();
      _setState(() {
        _connectionReady = true;
        _status = 'اتصال محلي بخادم RHM جاهز.';
        _error = null;
      });
      connected = true;
      await _loadProviders();
      await _loadProjects();
      await _restoreConversation();
    } on RhmApiException catch (error) {
      if (dialogContext.mounted) setDialogState(() => _error = error.message);
      if (mounted) _setState(() => _error = error.message);
    } catch (_) {
      if (dialogContext.mounted) {
        setDialogState(() => _error = 'تعذر الاتصال أو حفظ الإعدادات بأمان.');
      }
      if (mounted) _setState(() => _error = 'تعذر الاتصال أو حفظ الإعدادات بأمان.');
    } finally {
      candidate?.close();
      if (mounted) {
        if (dialogContext.mounted) setDialogState(() => _busy = false);
        _setState(() => _busy = false);
      }
    }
    if (connected && dialogContext.mounted) {
      Navigator.pop(dialogContext, true);
    }
  }


  Future<void> _ensureBackgroundSession(RhmApiClient api) async {
    String? existingAccess;
    String? existingRefresh;
    try {
      existingAccess = await _ChatScreenState._storage.read(
        key: 'rhm_device_worker_access_token',
      );
      existingRefresh = await _ChatScreenState._storage.read(
        key: 'rhm_device_worker_refresh_token',
      );
    } catch (_) {
      return;
    }
    if (existingAccess != null &&
        existingAccess.isNotEmpty &&
        existingRefresh != null &&
        existingRefresh.isNotEmpty) {
      return;
    }
    try {
      final session = await api.createBackgroundDeviceSession();
      await _ChatScreenState._storage.write(
        key: 'rhm_device_worker_access_token',
        value: session['access_token'] as String,
      );
      await _ChatScreenState._storage.write(
        key: 'rhm_device_worker_refresh_token',
        value: session['refresh_token'] as String,
      );
    } catch (_) {
      // Foreground chat remains usable if the optional background session
      // cannot be created; the next connection check will retry it.
    }
  }

  Future<void> _clearDeviceSessionCredentials() async {
    await _ChatScreenState._storage.delete(
      key: _ChatScreenState._deviceAccessTokenKey,
    );
    await _ChatScreenState._storage.delete(
      key: _ChatScreenState._deviceRefreshTokenKey,
    );
  }

  Future<void> _persistDeviceCredentials(
    String accessToken,
    String refreshToken,
  ) async {
    await _ChatScreenState._storage.write(
      key: _ChatScreenState._deviceAccessTokenKey,
      value: accessToken,
    );
    await _ChatScreenState._storage.write(
      key: _ChatScreenState._deviceRefreshTokenKey,
      value: refreshToken,
    );
    // Native runtime monitoring uses the public loopback /health liveness
    // endpoint, so it never receives or shares this rotating refresh token.
  }

  Future<void> _savePairedDeviceCredentials({
    required String accessToken,
    required String refreshToken,
    required String deviceId,
    required String privateKeySeed,
    required String publicKey,
  }) async {
    final url = _serverUrl.text.trim();
    final candidate = RhmApiClient(
      serverUrl: url,
      token: accessToken,
      refreshToken: refreshToken,
      onCredentialsRotated: _persistDeviceCredentials,
      onCredentialsInvalidated: _clearDeviceSessionCredentials,
    );
    try {
      await candidate.checkConnection();
      final effectiveRefreshToken = await _ChatScreenState._storage.read(
        key: _ChatScreenState._deviceRefreshTokenKey,
      ) ?? refreshToken;
      await _ChatScreenState._storage.write(
        key: _ChatScreenState._serverKey,
        value: url,
      );
      await _ChatScreenState._storage.write(
        key: _ChatScreenState._deviceAccessTokenKey,
        value: candidate.accessToken ?? accessToken,
      );
      await _ChatScreenState._storage.write(
        key: _ChatScreenState._deviceRefreshTokenKey,
        value: effectiveRefreshToken,
      );
      await _ChatScreenState._storage.write(
        key: _ChatScreenState._deviceIdKey,
        value: deviceId,
      );
      await _ChatScreenState._storage.write(
        key: _ChatScreenState._devicePrivateKeyKey,
        value: privateKeySeed,
      );
      await _ChatScreenState._storage.write(
        key: _ChatScreenState._devicePublicKeyKey,
        value: publicKey,
      );
      await _ChatScreenState._storage.delete(key: _ChatScreenState._tokenKey);
      await _ChatScreenState._storage.delete(key: 'rhm_device_worker_access_token');
      await _ChatScreenState._storage.delete(key: 'rhm_device_worker_refresh_token');
      final previous = _api;
      _api = candidate;
      _activeServerUrl = url;
      if (mounted) {
        _setState(() {
          _connectionReady = true;
          _status = 'تم ربط هذا الهاتف باعتماد مستقل وآمن.';
          _error = null;
        });
      }
      previous?.close();
      await _clearAndroidHealthToken();
      await _ensureBackgroundSession(candidate);
      await _loadProviders();
      await _loadProjects();
      await _restoreConversation();
    } catch (_) {
      candidate.close();
      rethrow;
    }
  }

  Future<void> _loadProviders() async {
    if (_api == null) return;
    _setState(() => _loadingProviders = true);
    try {
      final values = await _api!.getProviders();
      if (!mounted) return;
      _setState(() {
        _providers = values;
        final matches = values.where((p) => p.provider == _preferredProvider && p.configured && p.models.isNotEmpty);
        if (matches.isEmpty) { _preferredProvider = null; _preferredModel = null; }
        else if (_preferredModel != null && !matches.first.models.contains(_preferredModel)) {
          _preferredModel = null;
        }
      });
    } on RhmApiException catch (e) { if (mounted) _setState(() => _error = e.message); }
    finally { if (mounted) _setState(() => _loadingProviders = false); }
  }

  Future<void> _loadProjects() async {
    final api = _api;
    if (api == null) return;
    try {
      final projects = await api.listProjects();
      if (!mounted) return;
      _setState(() {
        _projects = projects;
        if (_composerDraftProjectName != null &&
            _projects.any((project) => project.name == _composerDraftProjectName) &&
            _pendingRequestId == null) {
          _selectedProjectName = _composerDraftProjectName;
        }
        if (_selectedProjectName != null &&
            !_projects.any((project) => project.name == _selectedProjectName) &&
            !_projectScopeInitialized) {
          _selectedProjectName = null;
        }
      });
    } on RhmApiException catch (error) {
      if (mounted) _setState(() => _error = error.message);
    }
  }
}
