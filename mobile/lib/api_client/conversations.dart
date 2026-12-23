part of '../api_client.dart';

/// Cancels an active server-sent event stream and closes its HTTP subscription.
class RhmStreamCancellation {
  final Completer<void> _completer = Completer<void>();

  bool get isCancelled => _completer.isCompleted;
  Future<void> get whenCancelled => _completer.future;

  void cancel() {
    if (!_completer.isCompleted) _completer.complete();
  }
}

class RhmStreamCancelledException extends RhmApiException {
  const RhmStreamCancelledException()
      : super('تم إيقاف توليد الرد بناءً على طلبك.');
}

extension RhmConversationsApi on RhmApiClient {
  Future<List<RhmConversation>> listConversations({int limit = 50}) async {
    final response = await _send(
      http.Request('GET', _endpoint('conversations?limit=$limit')),
    );
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل سجل المحادثات (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! List) throw const RhmApiException('استجابة سجل المحادثات غير صالحة.');
    return data.map(RhmConversation.fromJson).toList();
  }

  Future<RhmConversation> createConversation({String title = 'محادثة جديدة'}) async {
    final request = http.Request('POST', _endpoint('conversations'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'title': title});
    final response = await _send(request);
    if (response.statusCode != 201) {
      throw RhmApiException('تعذر إنشاء محادثة جديدة (HTTP ${response.statusCode}).');
    }
    return RhmConversation.fromJson(_decode(response));
  }

  Future<RhmConversation> renameConversation(String id, String title) async {
    final request = http.Request(
      'PATCH',
      _endpoint('conversations/${Uri.encodeComponent(id)}'),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'title': title});
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر إعادة تسمية المحادثة (HTTP ${response.statusCode}).');
    }
    return RhmConversation.fromJson(_decode(response));
  }

  Future<void> deleteConversation(String id) async {
    final request = http.Request(
      'DELETE',
      _endpoint('conversations/${Uri.encodeComponent(id)}'),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'confirm': true});
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر حذف المحادثة (HTTP ${response.statusCode}).');
    }
  }

  Future<RhmConversationPage> listConversationMessages(
    String conversationId, {
    int limit = 50,
    String? before,
  }) async {
    final query = <String, String>{'limit': '$limit'};
    if (before != null) query['before'] = before;
    final uri = _endpoint(
      'conversations/${Uri.encodeComponent(conversationId)}/messages',
    ).replace(queryParameters: query);
    final response = await _send(http.Request('GET', uri));
    if (response.statusCode != 200) {
      throw RhmApiException('تعذر تحميل رسائل المحادثة (HTTP ${response.statusCode}).');
    }
    final data = _decode(response);
    if (data is! Map<String, dynamic> || data['items'] is! List) {
      throw const RhmApiException('استجابة رسائل المحادثة غير صالحة.');
    }
    return RhmConversationPage(
      items: (data['items'] as List)
          .map(RhmConversationMessage.fromJson)
          .toList(),
      hasMore: data['has_more'] == true,
      nextBefore: data['next_before'] as String?,
    );
  }

  Future<RhmConversationTurn> sendConversationMessage(
    String conversationId,
    String prompt, {
    required String requestId,
    String? projectName,
    String? preferredProvider,
    String? preferredModel,
    bool allowCloudFallback = false,
  }) async {
    if (prompt.trim().isEmpty) {
      throw const RhmApiException('اكتب رسالة قبل الإرسال.');
    }
    final request = http.Request(
      'POST',
      _endpoint('conversations/${Uri.encodeComponent(conversationId)}/messages'),
    )
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({
        'prompt': prompt,
        'request_id': requestId,
        'project_name': projectName,
        'preferred_provider': preferredProvider,
        'preferred_model': preferredModel,
        'allow_cloud_fallback': allowCloudFallback,
      });
    // Local models can need several minutes on low-memory Android devices.
    // Keep this longer than the backend's Ollama read timeout so the client
    // does not abandon a generation that is still running on the server.
    final response = await _send(
      request,
      timeout: const Duration(minutes: 9),
    );
    if (response.statusCode != 200) {
      final data = _decode(response);
      final detail = data is Map<String, dynamic> && data['detail'] is String
          ? data['detail'] as String
          : 'HTTP ${response.statusCode}';
      throw RhmApiException('تعذر إكمال المحادثة: $detail');
    }
    return RhmConversationTurn.fromJson(_decode(response));
  }

  Future<RhmConversationTurn> sendConversationMessageStream(
    String conversationId,
    String prompt, {
    required String requestId,
    String? projectName,
    String? preferredProvider,
    String? preferredModel,
    bool allowCloudFallback = false,
    void Function(String delta)? onDelta,
    RhmStreamCancellation? cancellation,
  }) async {
    if (cancellation?.isCancelled ?? false) {
      throw const RhmStreamCancelledException();
    }
    if (prompt.trim().isEmpty) {
      throw const RhmApiException('اكتب رسالة قبل الإرسال.');
    }
    final request = http.Request(
      'POST',
      _endpoint(
        'conversations/${Uri.encodeComponent(conversationId)}/messages/stream',
      ),
    )
      ..headers['content-type'] = 'application/json'
      ..headers['accept'] = 'text/event-stream'
      ..body = jsonEncode({
        'prompt': prompt,
        'request_id': requestId,
        'project_name': projectName,
        'preferred_provider': preferredProvider,
        'preferred_model': preferredModel,
        'allow_cloud_fallback': allowCloudFallback,
      });

    final timeout = const Duration(minutes: 9);
    final streamed = await _sendStream(request, timeout: timeout);
    if (streamed.statusCode != 200) {
      final response = await http.Response.fromStream(streamed);
      final data = _decode(response);
      final detail = data is Map<String, dynamic> && data['detail'] is String
          ? data['detail'] as String
          : 'HTTP ${response.statusCode}';
      throw RhmApiException('تعذر استقبال الرد المتدفق: $detail');
    }

    var eventName = 'message';
    final dataLines = <String>[];
    RhmConversationTurn? completedTurn;

    void dispatchEvent() {
      if (dataLines.isEmpty) {
        eventName = 'message';
        return;
      }
      final payload = jsonDecode(dataLines.join('\n'));
      if (payload is! Map<String, dynamic>) {
        throw const RhmApiException('استجابة تدفق RHM غير صالحة.');
      }
      switch (eventName) {
        case 'delta':
          final delta = payload['delta'];
          if (delta is! String) {
            throw const RhmApiException('جزء الرد المتدفق غير صالح.');
          }
          onDelta?.call(delta);
          break;
        case 'done':
          completedTurn = RhmConversationTurn.fromJson(payload);
          break;
        case 'error':
          final detail = payload['detail'];
          throw RhmApiException(
            detail is String ? detail : 'تعذر إكمال الرد الصوتي.',
          );
      }
      eventName = 'message';
      dataLines.clear();
    }

    final iterator = StreamIterator<String>(
      streamed.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(timeout),
    );
    try {
      while (true) {
        if (cancellation?.isCancelled ?? false) {
          throw const RhmStreamCancelledException();
        }
        final hasLine = cancellation == null
            ? await iterator.moveNext()
            : await Future.any<bool>([
                iterator.moveNext(),
                cancellation.whenCancelled.then(
                  (_) => throw const RhmStreamCancelledException(),
                ),
              ]);
        if (!hasLine) break;
        final line = iterator.current;
        if (line.isEmpty) {
          dispatchEvent();
        } else if (line.startsWith('event:')) {
          eventName = line.substring(6).trim();
        } else if (line.startsWith('data:')) {
          dataLines.add(line.substring(5).trimLeft());
        }
      }
      if (dataLines.isNotEmpty) dispatchEvent();
    } on TimeoutException {
      throw const RhmApiException('انتهت مهلة انتظار رد RHM المتدفق.');
    } on FormatException {
      throw const RhmApiException('أرسل خادم RHM حدثًا متدفقًا غير صالح.');
    } finally {
      // Cancelling the HTTP body makes FastAPI detect the disconnected client
      // and close the Core/provider streaming generator.
      await iterator.cancel();
    }

    if (completedTurn == null && (cancellation?.isCancelled ?? false)) {
      throw const RhmStreamCancelledException();
    }
    final turn = completedTurn;
    if (turn == null) {
      throw const RhmApiException('انقطع تدفق RHM قبل تأكيد حفظ الرد.');
    }
    return turn;
  }
}
