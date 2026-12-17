part of '../api_client.dart';

extension RhmProvidersChatApi on RhmApiClient {
  Future<void> checkConnection({
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final response = await _send(
      http.Request('GET', _endpoint('mobile/health')),
      timeout: timeout,
    );
    if (response.statusCode != 200) {
      throw RhmApiException('RHM connection failed (HTTP ${response.statusCode}).');
    }
    final decoded = _decode(response);
    if (decoded is! Map<String, dynamic> || decoded['status'] != 'ok') {
      throw const RhmApiException('The RHM server did not confirm readiness.');
    }
  }

  Future<List<RhmProviderInfo>> getProviders() async {
    final response = await _send(http.Request('GET', _endpoint('providers')));
    if (response.statusCode != 200) throw RhmApiException('Provider discovery failed (HTTP ${response.statusCode}).');
    final data = _decode(response);
    if (data is! Map<String, dynamic> || data['providers'] is! List) throw const RhmApiException('Invalid provider response.');
    return (data['providers'] as List).map(RhmProviderInfo.fromJson).toList();
  }

  Future<String> testProvider(
    String provider, {
    String? model,
  }) async {
    final request = http.Request('POST', _endpoint('providers/test'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({
        'provider': provider,
        if (model != null) 'model': model,
      });
    final response = await _send(
      request,
      timeout: const Duration(seconds: 75),
    );
    final data = _decode(response);
    if (response.statusCode != 200) {
      final detail = data is Map<String, dynamic> && data['detail'] is String
          ? data['detail'] as String
          : 'provider_test_failed';
      throw RhmApiException(_providerTestError(detail));
    }
    if (data is! Map<String, dynamic> ||
        data['status'] != 'ok' ||
        data['provider'] != provider ||
        data['model'] is! String) {
      throw const RhmApiException('استجابة اختبار المزوّد غير صالحة.');
    }
    return data['model'] as String;
  }

  String _providerTestError(String code) => switch (code) {
        'provider_not_configured' =>
          'لم يُحفظ مفتاح هذا المزوّد. أضف المفتاح من إعدادات الذكاء الاصطناعي.',
        'provider_model_unavailable' =>
          'النموذج المحدد غير متاح لهذا المفتاح. حدّث قائمة النماذج واختر نموذجاً آخر.',
        'authentication_or_permission' =>
          'رفض المزوّد مفتاح API أو أن صلاحياته غير كافية. راجع المفتاح وقيود المشروع.',
        'insufficient_balance' =>
          'رصيد API غير كافٍ أو أن الفوترة غير مفعّلة لدى المزوّد.',
        'rate_limited' =>
          'تجاوزت حد الطلبات لدى المزوّد. انتظر قليلاً ثم أعد الاختبار.',
        'timeout' =>
          'انتهت مهلة استجابة المزوّد. تحقق من الإنترنت ثم أعد المحاولة.',
        'network_error' || 'connection_error' =>
          'تعذر الوصول إلى المزوّد. تحقق من اتصال الإنترنت.',
        'provider_server_error' =>
          'خدمة المزوّد تواجه عطلاً مؤقتاً. أعد المحاولة لاحقاً.',
        'invalid_response' =>
          'وصل رد غير متوقع من المزوّد. جرّب نموذجاً آخر أو أعد المحاولة.',
        'request_error' =>
          'رفض المزوّد الطلب. تحقق من اسم النموذج وإعدادات الحساب.',
        'no_chat_models' || 'no_models' =>
          'لم يعرض هذا المزوّد نموذج دردشة متاحاً لهذا المفتاح.',
        _ => 'فشل اختبار اتصال المزوّد. راجع إعدادات المفتاح والنموذج ثم أعد المحاولة.',
      };

  Future<RhmChatReply> sendChat(String prompt, {String? preferredProvider, String? preferredModel}) async {
    if (prompt.trim().isEmpty) {
      throw const RhmApiException('Enter a message before sending.');
    }
    final request = http.Request('POST', _endpoint('mobile/chat'))
      ..headers['content-type'] = 'application/json'
      ..body = jsonEncode({'prompt': prompt, 'preferred_provider': preferredProvider, 'preferred_model': preferredModel});
    final response = await _send(request);
    if (response.statusCode != 200) {
      throw RhmApiException('RHM chat failed (HTTP ${response.statusCode}).');
    }
    return RhmChatReply.fromJson(_decode(response));
  }
}
