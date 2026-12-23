part of 'chat_screen.dart';

extension _ChatScreenConversations on _ChatScreenState {
  Future<void> _restoreConversation() async {
    final api = _api;
    if (api == null) return;
    _setState(() => _loadingConversations = true);
    try {
      final savedId = await _ChatScreenState._storage.read(key: _ChatScreenState._conversationKey);
      final conversations = await api.listConversations();
      if (!mounted) return;
      final saved = conversations.where((item) => item.id == savedId);
      final selected = saved.isNotEmpty
          ? saved.first
          : (conversations.isNotEmpty ? conversations.first : null);
      _setState(() => _conversations = conversations);
      if (selected == null) {
        _setState(() {
          _conversationId = null;
          _conversationTitle = 'محادثة جديدة';
          _selectedProjectName = null;
          _projectScopeInitialized = false;
          _messages.clear();
          _hasOlderMessages = false;
          _nextMessageCursor = null;
        });
      } else {
        await _openConversation(selected, refreshList: false, force: true);
      }
      await _restorePendingTurn();
    } catch (error) {
      if (mounted) {
        _setState(() => _error = error is RhmApiException
            ? error.message
            : 'تعذر استعادة سجل المحادثات.');
      }
    } finally {
      if (mounted) _setState(() => _loadingConversations = false);
    }
  }

  Future<void> _refreshConversationList() async {
    final api = _api;
    if (api == null) return;
    try {
      final conversations = await api.listConversations();
      if (mounted) _setState(() => _conversations = conversations);
    } catch (error) {
      if (mounted) {
        _setState(() => _error = error is RhmApiException
            ? error.message
            : 'تعذر تحديث سجل المحادثات.');
      }
    }
  }

  Future<void> _openConversation(
    RhmConversation conversation, {
    bool refreshList = true,
    bool force = false,
  }) async {
    final api = _api;
    if (api == null || (_loadingConversations && !force)) return;
    if (!force &&
        _pendingRequestId != null &&
        _pendingConversationId != conversation.id) {
      final proceed = await _confirmDiscardPendingTurn('فتح محادثة أخرى');
      if (!proceed || !mounted) return;
    }
    _setState(() {
      _loadingConversations = true;
      _error = null;
    });
    try {
      final page = await api.listConversationMessages(conversation.id);
      if (!mounted) return;
      await _ChatScreenState._storage.write(key: _ChatScreenState._conversationKey, value: conversation.id);
      _setState(() {
        _hasUnreadBelow = false;
        _conversationId = conversation.id;
        _conversationTitle = conversation.title;
        _selectedProjectName = conversation.projectName;
        _projectScopeInitialized = conversation.projectScopeInitialized;
        _messages
          ..clear()
          ..addAll(page.items.map((item) => RhmChatMessage(
                item.role == 'user',
                item.content,
                provider: item.provider == null
                    ? null
                    : '${item.provider} · ${item.model ?? ''}',
              )));
        _hasOlderMessages = page.hasMore;
        _nextMessageCursor = page.nextBefore;
      });
      if (refreshList) await _refreshConversationList();
      _scrollToLatest(force: true);
    } catch (error) {
      if (mounted) {
        _setState(() => _error = error is RhmApiException
            ? error.message
            : 'تعذر فتح المحادثة المحفوظة.');
      }
    } finally {
      if (mounted) _setState(() => _loadingConversations = false);
    }
  }

  Future<void> _newConversation() async {
    final api = _api;
    if (_loadingConversations) return;
    if (api == null) {
      await _showConnectionSettings();
      return;
    }
    _setState(() => _loadingConversations = true);
    try {
      if (_pendingRequestId != null) {
        final proceed = await _confirmDiscardPendingTurn('بدء محادثة جديدة');
        if (!proceed || !mounted) return;
      }
      final conversation = await api.createConversation();
      if (!mounted) return;
      await _ChatScreenState._storage.write(key: _ChatScreenState._conversationKey, value: conversation.id);
      _setState(() {
        _hasUnreadBelow = false;
        _conversationId = conversation.id;
        _conversationTitle = conversation.title;
        _selectedProjectName = null;
        _projectScopeInitialized = false;
        _messages.clear();
        _hasOlderMessages = false;
        _nextMessageCursor = null;
        _error = null;
        _status = 'بدأت محادثة جديدة.';
      });
      await _refreshConversationList();
    } catch (error) {
      if (mounted) {
        _setState(() => _error = error is RhmApiException
            ? error.message
            : 'تعذر إنشاء محادثة جديدة.');
      }
    } finally {
      if (mounted) _setState(() => _loadingConversations = false);
    }
  }

  Future<void> _renameConversation(RhmConversation conversation) async {
    final api = _api;
    if (api == null || _loadingConversations) return;
    _setState(() => _loadingConversations = true);
    final controller = TextEditingController(text: conversation.title);
    try {
      final title = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('إعادة تسمية المحادثة'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'عنوان المحادثة'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('حفظ'),
            ),
          ],
        ),
      );
      if (!mounted || title == null || title.isEmpty) return;
      final renamed = await api.renameConversation(conversation.id, title);
      if (!mounted) return;
      if (_conversationId == renamed.id) {
        _setState(() => _conversationTitle = renamed.title);
      }
      await _refreshConversationList();
    } catch (error) {
      if (mounted) {
        _setState(() => _error = error is RhmApiException
            ? error.message
            : 'تعذر إعادة تسمية المحادثة.');
      }
    } finally {
      controller.dispose();
      if (mounted) _setState(() => _loadingConversations = false);
    }
  }

  Future<void> _deleteConversation(RhmConversation conversation) async {
    final api = _api;
    if (api == null || _loadingConversations) return;
    _setState(() => _loadingConversations = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('حذف المحادثة؟'),
          content: const Text('سيتم حذف المحادثة وجميع رسائلها نهائيًا من سجل RHM.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('حذف المحادثة'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await api.deleteConversation(conversation.id);
      if (!mounted) return;
      if (_conversationId == conversation.id) {
        _setState(() {
          _conversationId = null;
          _conversationTitle = 'محادثة جديدة';
          _selectedProjectName = null;
          _projectScopeInitialized = false;
          _messages.clear();
          _hasOlderMessages = false;
          _nextMessageCursor = null;
        });
        try {
          await _ChatScreenState._storage.delete(key: _ChatScreenState._conversationKey);
        } catch (_) {
          // The server deletion has committed; stale active-conversation storage
          // is handled as a best-effort preference cleanup.
        }
      }
      if (_pendingConversationId == conversation.id) {
        try {
          await _clearPendingTurn();
        } catch (_) {
          // The server deletion has committed; pending-key cleanup is recoverable.
        }
      }
      await _refreshConversationList();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حذف المحادثة ورسائلها.')),
        );
      }
    } catch (error) {
      if (mounted) {
        _setState(() => _error = error is RhmApiException
            ? error.message
            : 'تعذر حذف المحادثة.');
      }
    } finally {
      if (mounted) _setState(() => _loadingConversations = false);
    }
  }



  Future<void> _loadOlderMessages() async {
    final api = _api;
    final id = _conversationId;
    final cursor = _nextMessageCursor;
    if (api == null || id == null || cursor == null || _loadingOlderMessages) return;

    // Preserve the visible message anchor while the next page is prepended.
    final previousPixels = _scrollController.hasClients
        ? _scrollController.position.pixels
        : 0.0;
    final previousMaxExtent = _scrollController.hasClients
        ? _scrollController.position.maxScrollExtent
        : 0.0;

    _setState(() => _loadingOlderMessages = true);
    try {
      final page = await api.listConversationMessages(
        id,
        before: cursor,
      );
      if (!mounted) return;
      _setState(() {
        _messages.insertAll(
          0,
          page.items.map((item) => RhmChatMessage(
                item.role == 'user',
                item.content,
                provider: item.provider == null
                    ? null
                    : '${item.provider} · ${item.model ?? ''}',
              )),
        );
        _hasOlderMessages = page.hasMore;
        _nextMessageCursor = page.nextBefore;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final position = _scrollController.position;
        final insertedExtent = position.maxScrollExtent - previousMaxExtent;
        final target = (previousPixels + insertedExtent)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        position.jumpTo(target);
      });
    } catch (error) {
      if (mounted) {
        _setState(() => _error = error is RhmApiException
            ? error.message
            : 'تعذر تحميل الرسائل الأقدم.');
      }
    } finally {
      if (mounted) _setState(() => _loadingOlderMessages = false);
    }
  }

  Future<void> _sendMessage() async {
    if (_voiceListening || _voiceInitializing) {
      await _stopVoiceInput();
    }
    final api = _api;
    final text = _prompt.text.trim();
    if (api == null) {
      await _showConnectionSettings();
      return;
    }
    if (text.isEmpty || _busy) return;
    if (_pendingRequestId != null &&
        (_pendingPrompt != text || _pendingConversationId != _conversationId)) {
      final proceed = await _confirmDiscardPendingTurn('إرسال رسالة مختلفة');
      if (!proceed || !mounted) return;
    }
    final streamCancellation = RhmStreamCancellation();
    _activeStreamCancellation = streamCancellation;

    _setState(() {
      _busy = true;
      _error = null;
      _status = 'جارٍ حفظ الرسالة وإرسالها إلى RHM…';
    });

    var pendingRequestId = _pendingRequestId;
    var streamedAssistantText = '';
    var streamedMessageAdded = false;
    Timer? streamRenderTimer;
    final speakVoiceReply = _voiceReplyPending;
    final voicePlaybackEpoch = speakVoiceReply ? ++_voicePlaybackEpoch : _voicePlaybackEpoch;
    if (speakVoiceReply) {
      _voiceSpeechBuffer = '';
      _voiceSpeechQueue = Future<void>.value();
    }
    try {
      // Persist the exact composer content before creating a conversation or
      // sending network requests, so an app/process restart cannot lose it.
      _composerDraftTimer?.cancel();
      _composerDraftTimer = null;
      await _saveComposerDraft(text);
      if (!mounted) return;
      _prompt.clear();
      var conversationId = _conversationId;
      if (conversationId == null) {
        final conversation = await api.createConversation(
          title: text.length > 48 ? '${text.substring(0, 48)}…' : text,
        );
        conversationId = conversation.id;
        await _ChatScreenState._storage.write(key: _ChatScreenState._conversationKey, value: conversationId);
        if (!mounted) return;
        _setState(() {
          _conversationId = conversationId;
          _conversationTitle = conversation.title;
        });
      } else if (_messages.isEmpty && _conversationTitle == 'محادثة جديدة') {
        final title = text.length > 48 ? '${text.substring(0, 48)}…' : text;
        final renamed = await api.renameConversation(conversationId, title);
        if (mounted) _setState(() => _conversationTitle = renamed.title);
      }

      final activeConversationId = conversationId;
      if (!mounted) return;
      final isRetry = _pendingRequestId != null &&
          _pendingPrompt == text &&
          _pendingConversationId == activeConversationId;
      if (!isRetry || pendingRequestId == null) {
        pendingRequestId = const Uuid().v4();
        await _savePendingTurn(
          requestId: pendingRequestId,
          prompt: text,
          conversationId: activeConversationId,
          provider: _preferredProvider,
          model: _preferredModel,
          projectName: _selectedProjectName,
          allowCloudFallback: _cloudFallbackEnabled,
        );
      }

      if (!mounted) return;
      final existingLastUserMessage = _messages.isNotEmpty &&
          _messages.last.isUser &&
          _messages.last.text == text;
      final allowCloudFallbackForTurn = isRetry
          ? _pendingAllowCloudFallback
          : _cloudFallbackEnabled;
      final restoredCompletedTurn = isRetry &&
          _messages.length >= 2 &&
          _messages[_messages.length - 2].isUser &&
          _messages[_messages.length - 2].text == text &&
          !_messages.last.isUser;
      if (!isRetry || (!existingLastUserMessage && !restoredCompletedTurn)) {
        _setState(() {
          _hasUnreadBelow = false;
          _messages.add(RhmChatMessage(true, text));
          _status = 'تم حفظ رسالتك؛ ينتظر رد RHM…';
        });
      }
      _scrollToLatest(force: true);

      final turn = await api.sendConversationMessageStream(
        activeConversationId,
        text,
        requestId: pendingRequestId,
        projectName: isRetry ? _pendingProjectName : _selectedProjectName,
        preferredProvider: isRetry ? _pendingProvider : _preferredProvider,
        preferredModel: isRetry ? _pendingModel : _preferredModel,
        allowCloudFallback: allowCloudFallbackForTurn,
        cancellation: streamCancellation,
        onDelta: (delta) {
          streamedAssistantText += delta;
          if (speakVoiceReply) {
            _queueVoiceReplyDelta(delta, voicePlaybackEpoch);
          }
          if (streamRenderTimer?.isActive ?? false) return;
          streamRenderTimer = Timer(const Duration(milliseconds: 45), () {
            if (!mounted || streamedAssistantText.isEmpty) return;
            _setState(() {
              final partial = RhmChatMessage(
                false,
                streamedAssistantText,
                provider: 'RHM · جارٍ الرد',
              );
              if (streamedMessageAdded &&
                  _messages.isNotEmpty &&
                  !_messages.last.isUser) {
                _messages[_messages.length - 1] = partial;
              } else {
                _messages.add(partial);
                streamedMessageAdded = true;
              }
            });
            _scrollToLatest(force: false);
          });
        },
      );
      streamRenderTimer?.cancel();
      if (!mounted) return;
      final shouldFollowResponse = _isNearLatest();
      _setState(() {
        _hasUnreadBelow = !shouldFollowResponse;
        final alreadyRenderedTurn = isRetry &&
            _messages.length >= 2 &&
            _messages[_messages.length - 2].isUser &&
            _messages[_messages.length - 2].text == text &&
            !_messages.last.isUser &&
            _messages.last.text == turn.assistantMessage.content;
        if (streamedMessageAdded &&
            _messages.isNotEmpty &&
            !_messages.last.isUser) {
          _messages[_messages.length - 1] = RhmChatMessage(
            false,
            turn.assistantMessage.content,
            provider: '${turn.assistantMessage.provider ?? 'RHM'} · ${turn.assistantMessage.model ?? ''}',
          );
        } else if (!alreadyRenderedTurn &&
            (_messages.isEmpty ||
                _messages.last.isUser ||
                _messages.last.text != turn.assistantMessage.content)) {
          _messages.add(RhmChatMessage(
            false,
            turn.assistantMessage.content,
            provider: '${turn.assistantMessage.provider ?? 'RHM'} · ${turn.assistantMessage.model ?? ''}',
          ));
        }
        _status = turn.replayed
            ? 'استُعيد الرد السابق بأمان دون تكرار الرسالة.'
            : 'تم حفظ المحادثة والرد في سجل RHM.';
      });
      if (speakVoiceReply) {
        await _flushVoiceReply(voicePlaybackEpoch);
      }
      if (_prompt.text.trim().isEmpty) {
        await _clearComposerDraft();
      } else {
        await _persistComposerDraft(_prompt.text);
      }
      await _clearPendingTurn();
      _projectScopeInitialized = true;
      await _refreshConversationList();
      if (shouldFollowResponse) _scrollToLatest(force: true);
    } on RhmStreamCancelledException {
      streamRenderTimer?.cancel();
      _voicePlaybackEpoch++;
      _voiceSpeechBuffer = '';
      _voiceSpeechQueue = Future<void>.value();
      _voiceReplyPending = speakVoiceReply;
      unawaited(_tts.stop());
      if (streamedMessageAdded) {
        _setState(() {
          if (_messages.isNotEmpty && !_messages.last.isUser) {
            _messages.removeLast();
          }
        });
      }
      if (mounted) {
        _setState(() {
          _error = null;
          _status = 'أوقف RHM التوليد. يمكنك إعادة المحاولة وسيُستخدم معرّف الطلب نفسه.';
          final draftToRestore = _prompt.text.trim().isEmpty ? text : _prompt.text;
          _prompt.value = TextEditingValue(
            text: draftToRestore,
            selection: TextSelection.collapsed(offset: draftToRestore.length),
          );
          _scheduleComposerDraftSave(draftToRestore);
        });
      }
    } on RhmApiException catch (error) {
      streamRenderTimer?.cancel();
      if (streamedAssistantText.isNotEmpty && mounted) {
        _voicePlaybackEpoch++;
        _voiceSpeechBuffer = '';
        _voiceSpeechQueue = Future<void>.value();
        _voiceReplyPending = speakVoiceReply;
        unawaited(_tts.stop());
        if (streamedMessageAdded) {
          _setState(() {
            if (_messages.isNotEmpty && !_messages.last.isUser) {
              _messages.removeLast();
            }
          });
        }
      }
      if (mounted) {
        _setState(() {
          _error = error.message;
          _status = 'لم نتأكد من اكتمال الرسالة. أعد المحاولة؛ سيُستخدم معرّف الطلب نفسه.';
          final draftToRestore = _prompt.text.trim().isEmpty ? text : _prompt.text;
          _prompt.value = TextEditingValue(
            text: draftToRestore,
            selection: TextSelection.collapsed(offset: draftToRestore.length),
          );
          _scheduleComposerDraftSave(draftToRestore);
        });
      }
    } catch (_) {
      streamRenderTimer?.cancel();
      if (streamedAssistantText.isNotEmpty && mounted) {
        _voicePlaybackEpoch++;
        _voiceSpeechBuffer = '';
        _voiceSpeechQueue = Future<void>.value();
        _voiceReplyPending = speakVoiceReply;
        unawaited(_tts.stop());
        if (streamedMessageAdded) {
          _setState(() {
            if (_messages.isNotEmpty && !_messages.last.isUser) {
              _messages.removeLast();
            }
          });
        }
      }
      if (mounted) {
        _setState(() {
          _error = 'تعذر إكمال المحادثة. تحقق من اتصال الخادم ثم أعد المحاولة.';
          _status = 'احتفظ RHM بمعرّف الطلب لإعادة المحاولة دون تكرار.';
          final draftToRestore = _prompt.text.trim().isEmpty ? text : _prompt.text;
          _prompt.value = TextEditingValue(
            text: draftToRestore,
            selection: TextSelection.collapsed(offset: draftToRestore.length),
          );
          _scheduleComposerDraftSave(draftToRestore);
        });
      }
    } finally {
      if (identical(_activeStreamCancellation, streamCancellation)) {
        _activeStreamCancellation = null;
      }
      if (mounted) _setState(() => _busy = false);
    }
  }

  void _stopGeneration() {
    final cancellation = _activeStreamCancellation;
    if (!_busy || cancellation == null) return;
    cancellation.cancel();
    _voicePlaybackEpoch++;
    _voiceSpeechBuffer = '';
    unawaited(_tts.stop());
  }
}
