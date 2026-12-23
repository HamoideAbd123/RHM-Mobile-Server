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


}
