/// Accumulates partial Android speech-recognition results without duplicating
/// words as the platform revises its interim transcript.
class RhmVoiceInputDraft {
  String _prefix = '';
  String _recognizedText = '';

  bool get hasRecognizedText => _recognizedText.trim().isNotEmpty;

  void begin(String existingText) {
    _prefix = existingText;
    _recognizedText = '';
  }

  String update(String recognizedWords) {
    _recognizedText = recognizedWords.trim();
    if (_recognizedText.isEmpty) return _prefix;
    final hasTrailingSpace = RegExp(r'\s$').hasMatch(_prefix);
    final separator = _prefix.isEmpty || hasTrailingSpace ? '' : ' ';
    return '$_prefix$separator$_recognizedText';
  }

  void clear() {
    _prefix = '';
    _recognizedText = '';
  }
}
