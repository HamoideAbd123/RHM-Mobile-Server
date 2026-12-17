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
  }

  Future<void> _showCloudProviderCredentials() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final controllers = <String, TextEditingController>{
      'gemini': TextEditingController(
        text: await _ChatScreenState._storage.read(
          key: _ChatScreenState._geminiApiKeyStorageKey,
        ) ?? '',
      ),
      'deepseek': TextEditingController(
        text: await _ChatScreenState._storage.read(
          key: _ChatScreenState._deepseekApiKeyStorageKey,
        ) ?? '',
      ),
      'openai': TextEditingController(
        text: await _ChatScreenState._storage.read(
          key: _ChatScreenState._openaiApiKeyStorageKey,
        ) ?? '',
      ),
    };
    if (!mounted) {
      for (final controller in controllers.values) {
        controller.dispose();
      }
      return;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('مفاتيح مزوّدي الذكاء الاصطناعي'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controllers['gemini'],
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Google Gemini API key',
                  helperText: 'يُحفظ مشفّراً على الهاتف. اتركه فارغاً لإزالته.',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controllers['deepseek'],
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'DeepSeek API key'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controllers['openai'],
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'OpenAI API key'),
              ),
              const SizedBox(height: 8),
              const Text(
                'لا تُرسل المفاتيح إلى خادم خارجي من التطبيق. تمرّر إلى خدمة Python المحلية عند تشغيلها، ولا تُخزّن في SQLite أو السجلات.',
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
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حفظ المفاتيح'),
          ),
        ],
      ),
    );

    if (saved == true) {
      final values = <String, String>{
        'gemini': controllers['gemini']!.text.trim(),
        'deepseek': controllers['deepseek']!.text.trim(),
        'openai': controllers['openai']!.text.trim(),
      };
      final keys = <String, String>{
        'gemini': _ChatScreenState._geminiApiKeyStorageKey,
        'deepseek': _ChatScreenState._deepseekApiKeyStorageKey,
        'openai': _ChatScreenState._openaiApiKeyStorageKey,
      };
      try {
        for (final provider in values.keys) {
          final value = values[provider]!;
          final key = keys[provider]!;
          if (value.isEmpty) {
            await _ChatScreenState._storage.delete(key: key);
          } else {
            await _ChatScreenState._storage.write(key: key, value: value);
          }
        }
        await _restoreEmbeddedConnection();
        if (!_connectionReady) {
          throw const RhmApiException(
            'تعذر إعادة الاتصال بالخادم المحلي بعد تحديث مفاتيح المزوّدين.',
          );
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تم حفظ إعدادات المزوّدين في التخزين الآمن.')),
          );
        }
      } catch (_) {
        if (mounted) {
          _setState(() {
            _error = 'تعذر تحديث مفاتيح المزوّدين في الخادم المحلي. لم تُعرض المفاتيح في رسالة الخطأ.';
          });
        }
      }
    }
    for (final controller in controllers.values) {
      controller.dispose();
    }
  }

  Future<void> _testSelectedProvider() async {
    final api = _api;
    final provider = _preferredProvider;
    if (api == null || provider == null || _testingProvider) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('اتصل بخادم RHM واختر مزوّداً سحابياً أولاً.'),
          ),
        );
      }
      return;
    }

    _setState(() {
      _testingProvider = true;
      _error = null;
    });
    try {
      final model = await api.testProvider(
        provider,
        model: _preferredModel,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('نجح الاتصال بـ $provider باستخدام النموذج $model.'),
        ),
      );
    } on RhmApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.message),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذر اختبار المزوّد. تحقق من الإنترنت ثم أعد المحاولة.'),
        ),
      );
    } finally {
      if (mounted) _setState(() => _testingProvider = false);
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

  Future<List<RhmProviderInfo>> _refreshProvidersForSettings() async {
    final api = _api;
    if (api == null) {
      throw const RhmApiException('خادم RHM غير متصل.');
    }
    final values = await api.getProviders();
    if (!mounted) return values;
    _setState(() {
      _providers = values;
      final matches = values.where(
        (provider) =>
            provider.provider == _preferredProvider &&
            provider.configured &&
            provider.models.isNotEmpty,
      );
      if (matches.isEmpty) {
        _preferredProvider = null;
        _preferredModel = null;
      } else if (_preferredModel != null &&
          !matches.first.models.contains(_preferredModel)) {
        _preferredModel = null;
      }
    });
    await _persistAppPreferences();
    return values;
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
