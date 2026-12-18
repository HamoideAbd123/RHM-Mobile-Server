part of 'chat_screen.dart';

extension _ChatScreenVoice on _ChatScreenState {
  bool _isOfflineVoice(Map<dynamic, dynamic> voice) {
    final requirement = voice['network_required'];
    return requirement == false ||
        requirement == 0 ||
        requirement == '0' ||
        requirement == 'false';
  }

  Future<void> _copyMessage(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم نسخ الرسالة.'),
          duration: Duration(seconds: 2),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر نسخ الرسالة على هذا الجهاز.')),
      );
    }
  }

  Future<void> _toggleVoiceInput() async {
    if (_voiceInitializing) return;
    if (_voiceListening) {
      await _stopVoiceInput();
      return;
    }
    await _startVoiceInput();
  }

  Future<void> _startVoiceInput() async {
    if (_voiceInitializing || _voiceListening) return;
    if (_busy) {
      _stopGeneration();
      // Wait for the cancellation handler to restore the exact prompt before
      // voice results start editing the same composer.
      for (var attempt = 0; attempt < 100 && _busy && mounted; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (!mounted) return;
      if (_busy) {
        _setState(() {
          _error = 'لم يتوقف توليد الرد في الوقت المحدد؛ لم يبدأ الميكروفون.';
          _status = 'أعد المحاولة بعد انتهاء الطلب الحالي.';
        });
        return;
      }
    }

    final epoch = ++_voiceInputEpoch;
    _voicePlaybackEpoch++;
    _voiceSpeechBuffer = '';
    _voiceReplyPending = false;
    unawaited(_tts.stop());
    _voiceInputDraft.begin(_prompt.text);

    _setState(() {
      _voiceInitializing = true;
      _error = null;
      _status = 'جارٍ تهيئة التعرف الصوتي على الجهاز…';
    });

    try {
      // SpeechToText is a shared singleton. Supply listeners during first
      // initialization and rebind the mutable callbacks afterward as well:
      // initialize() returns early on an already initialized singleton.
      if (!_speechInitialized) {
        final available = await _speech.initialize(
          onError: (error) => _handleVoiceRecognitionError(epoch, error),
          onStatus: (status) => _handleVoiceRecognitionStatus(epoch, status),
        );
        if (!available) {
          throw const FormatException(
            'خدمة التعرف الصوتي غير متاحة. تحقق من تثبيت خدمة كلام متوافقة في Android.',
          );
        }
        _speechInitialized = true;
      }
      _speech.errorListener = (error) =>
          _handleVoiceRecognitionError(epoch, error);
      _speech.statusListener = (status) =>
          _handleVoiceRecognitionStatus(epoch, status);
      if (!await _speech.hasPermission) {
        throw const FormatException(
          'إذن الميكروفون غير ممنوح. افتح إعدادات Android واسمح لـ RHM باستخدام الميكروفون.',
        );
      }

      final locales = await _speech.locales();
      final requested = _locale.toLowerCase().replaceAll('_', '-');
      final language = requested.split('-').first;
      final matching = locales.where((item) {
        final candidate = item.localeId.toLowerCase().replaceAll('_', '-');
        return candidate == requested ||
            candidate.startsWith('$requested-') ||
            candidate.split('-').first == language;
      }).toList()
        ..sort((left, right) {
          final leftId = left.localeId.toLowerCase().replaceAll('_', '-');
          final rightId = right.localeId.toLowerCase().replaceAll('_', '-');
          return (leftId == requested ? 0 : 1)
              .compareTo(rightId == requested ? 0 : 1);
        });
      if (matching.isEmpty) {
        throw FormatException(
          'لا توجد لغة تعرف صوتي مثبتة تطابق $_locale. افحص اللغات من صفحة تشخيص الصوت.',
        );
      }
      if (!mounted || epoch != _voiceInputEpoch) return;

      final selectedLocale = matching.first;
      _setState(() {
        _voiceInitializing = false;
        _voiceListening = true;
        _status = _offlineRecognition
            ? 'استمع RHM الآن عبر تعرف محلي على الجهاز (${selectedLocale.localeId}). راجع النص قبل الإرسال.'
            : 'استمع RHM الآن عبر خدمة التعرف في Android (${selectedLocale.localeId}). قد تستخدم الخدمة الشبكة؛ راجع النص قبل الإرسال.';
      });

      await _speech.listen(
        onResult: (result) => _applyVoiceRecognitionResult(result, epoch),
        listenOptions: SpeechListenOptions(
          localeId: selectedLocale.localeId,
          listenFor: const Duration(seconds: 45),
          partialResults: true,
          cancelOnError: true,
          onDevice: _offlineRecognition,
          listenMode: ListenMode.dictation,
        ),
      );
    } catch (error) {
      if (!mounted || epoch != _voiceInputEpoch) return;
      _setState(() {
        _voiceInitializing = false;
        _voiceListening = false;
        _error = error is FormatException
            ? error.message
            : 'تعذر بدء الإملاء الصوتي. تحقق من إذن الميكروفون وخدمة التعرف والاتصال.';
        _status = 'لم يبدأ الاستماع. لم تُرسل أي بيانات صوتية إلى RHM.';
      });
    } finally {
      if (mounted && epoch == _voiceInputEpoch && _voiceInitializing) {
        _setState(() => _voiceInitializing = false);
      }
    }
  }

  void _applyVoiceRecognitionResult(
    SpeechRecognitionResult result,
    int epoch,
  ) {
    if (!mounted || epoch != _voiceInputEpoch) return;
    final text = _voiceInputDraft.update(result.recognizedWords);
    _prompt.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _scheduleComposerDraftSave(text);
    if (result.finalResult) {
      _setState(() {
        _voiceListening = false;
        _voiceReplyPending = _voiceInputDraft.hasRecognizedText;
        _status = _voiceInputDraft.hasRecognizedText
            ? 'اكتمل التعرف. راجع النص ثم اضغط إرسال؛ سيقرأ RHM الرد صوتيًا.'
            : 'انتهى الاستماع دون نص واضح. حاول مجددًا أو اكتب رسالتك.';
      });
    } else {
      _setState(() {
        _status = 'جارٍ تحويل صوتك إلى نص…';
      });
    }
  }

  void _handleVoiceRecognitionStatus(int epoch, String status) {
    if (!mounted || epoch != _voiceInputEpoch) return;
    if (status == SpeechToText.listeningStatus) {
      _setState(() => _voiceListening = true);
    } else if (status == SpeechToText.notListeningStatus ||
        status == SpeechToText.doneStatus) {
      _setState(() {
        _voiceListening = false;
        if (_voiceInputDraft.hasRecognizedText) {
          _voiceReplyPending = true;
        }
      });
    }
  }

  void _handleVoiceRecognitionError(
    int epoch,
    SpeechRecognitionError error,
  ) {
    if (!mounted || epoch != _voiceInputEpoch) return;
    _setState(() {
      _voiceListening = false;
      _voiceInitializing = false;
      _error = error.permanent
          ? 'توقفت خدمة التعرف الصوتي بسبب خطأ في الإعداد أو الإذن. راجع تشخيص الصوت.'
          : 'انقطع التعرف الصوتي قبل اكتمال العبارة. احتفظ RHM بالنص الجزئي للمراجعة.';
      if (_voiceInputDraft.hasRecognizedText) {
        _voiceReplyPending = true;
      }
    });
  }

  Future<void> _stopVoiceInput() async {
    if (!_voiceListening && !_voiceInitializing) return;
    final wasOnlyInitializing = _voiceInitializing && !_voiceListening;
    _setState(() {
      _voiceListening = false;
      _voiceInitializing = false;
      _status = wasOnlyInitializing
          ? 'جارٍ إلغاء تهيئة الاستماع…'
          : 'جارٍ إنهاء الاستماع وحفظ النص المتعرف عليه…';
    });

    if (wasOnlyInitializing) {
      // Invalidate the in-flight locale/initialize continuation so it cannot
      // start recording after the user has already pressed Stop.
      _voiceInputEpoch++;
      try {
        await _speech.cancel();
      } catch (_) {
        // The new epoch still prevents a late initialize result from listening.
      }
      if (mounted) {
        _setState(() {
          _status = 'أُلغي بدء الاستماع. لم يبدأ تسجيل صوت.';
        });
      }
      return;
    }

    try {
      // stop(), unlike cancel(), allows the platform to deliver its final
      // transcript. Keep the epoch unchanged so that final callback is kept.
      await _speech.stop();
    } catch (_) {
      // Keep recognized text even if the platform stop call fails.
    }
    if (!mounted) return;
    _setState(() {
      _voiceReplyPending = _voiceInputDraft.hasRecognizedText;
      _status = _voiceInputDraft.hasRecognizedText
          ? 'تم إيقاف الاستماع. راجع النص ثم اضغط إرسال.'
          : 'أوقف الاستماع دون نص؛ يمكنك المحاولة مرة أخرى.';
    });
  }

  Future<void> _speakResponse(String text) async {
    if (!mounted) return;
    final language = _locale.split('-').first.toLowerCase();
    final preferredLocale = _locale.toLowerCase().replaceAll('_', '-');

    try {
      final dynamic rawVoices = await _tts.getVoices;
      if (!mounted) return;
      final voices = (rawVoices as List<dynamic>? ?? const [])
          .whereType<Map<dynamic, dynamic>>()
          .where((voice) {
            final locale = voice['locale'];
            if (locale is! String) return false;
            final normalized = locale.toLowerCase().replaceAll('_', '-');
            return normalized == preferredLocale ||
                normalized == language ||
                normalized.startsWith('$language-');
          })
          .toList()
        ..sort((left, right) {
          final leftLocale = left['locale'].toString().toLowerCase().replaceAll('_', '-');
          final rightLocale = right['locale'].toString().toLowerCase().replaceAll('_', '-');
          return (leftLocale == preferredLocale ? 0 : 1)
              .compareTo(rightLocale == preferredLocale ? 0 : 1);
        });

      var usingOfflineVoice = false;
      if (voices.isEmpty) {
        final available = await _tts.isLanguageAvailable(_locale);
        if (available != true) {
          throw StateError('No voice available for the selected language.');
        }
        await _tts.setLanguage(_locale);
      } else {
        final offline = voices.where(_isOfflineVoice).toList();
        final selected = offline.isNotEmpty ? offline.first : voices.first;
        usingOfflineVoice = _isOfflineVoice(selected);
        await _tts.setVoice({
          'name': selected['name'].toString(),
          'locale': selected['locale'].toString(),
        });
      }

      await _tts.setSpeechRate(0.48);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(true);
      if (!mounted) return;
      _setState(() {
        _error = null;
        _status = usingOfflineVoice
            ? 'تتم قراءة الرد بصوت محلي مثبت على الجهاز.'
            : 'تتم قراءة الرد عبر محرك الصوت المتاح؛ قد يحتاج هذا الصوت إلى الإنترنت.';
      });
      final result = await _tts.speak(text, focus: true);
      if (result != 1 && mounted) {
        _setState(() {
          _error = 'لم يبدأ محرك الصوت القراءة. تحقق من إعدادات تحويل النص إلى كلام في Android.';
        });
      }
    } catch (_) {
      if (mounted) {
        _setState(() {
          _error = 'لا يتوفر صوت مناسب للغة المختارة. ثبّت صوتًا عربيًا/إنجليزيًا من إعدادات Android أو غيّر محرك تحويل النص إلى كلام.';
        });
      }
    }
  }

  void _queueVoiceReplyDelta(String delta, int epoch) {
    if (epoch != _voicePlaybackEpoch || !_voiceReplyPending) return;
    _voiceSpeechBuffer += delta;

    while (_voiceSpeechBuffer.isNotEmpty) {
      final sentenceBoundary = RegExp(r'[.!?؟]+(?:\s+|$)|\n+')
          .firstMatch(_voiceSpeechBuffer);
      String chunk;
      if (sentenceBoundary != null) {
        chunk = _voiceSpeechBuffer.substring(0, sentenceBoundary.end).trim();
        _voiceSpeechBuffer =
            _voiceSpeechBuffer.substring(sentenceBoundary.end).trimLeft();
      } else {
        if (_voiceSpeechBuffer.length <= 180) return;
        final splitAt = _voiceSpeechBuffer.lastIndexOf(' ', 180);
        if (splitAt < 60) return;
        chunk = _voiceSpeechBuffer.substring(0, splitAt).trim();
        _voiceSpeechBuffer = _voiceSpeechBuffer.substring(splitAt).trimLeft();
      }

      if (chunk.isNotEmpty) {
        _voiceSpeechQueue = _voiceSpeechQueue.then((_) async {
          if (!mounted || epoch != _voicePlaybackEpoch) return;
          await _speakResponse(chunk);
        });
      }
    }
  }

  Future<void> _flushVoiceReply(int epoch) async {
    final remaining = _voiceSpeechBuffer.trim();
    _voiceSpeechBuffer = '';
    if (remaining.isNotEmpty && epoch == _voicePlaybackEpoch) {
      _voiceSpeechQueue = _voiceSpeechQueue.then((_) async {
        if (!mounted || epoch != _voicePlaybackEpoch) return;
        await _speakResponse(remaining);
      });
    }
    await _voiceSpeechQueue;
    if (epoch == _voicePlaybackEpoch) _voiceReplyPending = false;
  }

}
