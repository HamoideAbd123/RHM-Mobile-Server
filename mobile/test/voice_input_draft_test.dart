import 'package:flutter_test/flutter_test.dart';
import 'package:rhm_mobile/voice_input_draft.dart';

void main() {
  group('RhmVoiceInputDraft', () {
    test('replaces interim recognition text instead of duplicating it', () {
      final draft = RhmVoiceInputDraft()..begin('');
      expect(draft.update('مرحبًا'), 'مرحبًا');
      expect(draft.update('مرحبًا يا RHM'), 'مرحبًا يا RHM');
      expect(draft.hasRecognizedText, isTrue);
    });

    test('preserves a typed prefix and existing whitespace', () {
      final draft = RhmVoiceInputDraft()..begin('راجع ملف المشروع ');
      expect(draft.update('ثم حدّث المهام'), 'راجع ملف المشروع ثم حدّث المهام');
    });

    test('does not insert an empty transcript or leave stale voice text', () {
      final draft = RhmVoiceInputDraft()..begin('نص موجود');
      expect(draft.update('   '), 'نص موجود');
      expect(draft.hasRecognizedText, isFalse);
      draft.clear();
      expect(draft.update('صوت جديد'), 'صوت جديد');
      expect(draft.hasRecognizedText, isTrue);
    });
  });
}
