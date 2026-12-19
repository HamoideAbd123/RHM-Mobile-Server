import 'package:flutter_test/flutter_test.dart';
import 'package:rhm_mobile/voice_recognition_disclosure.dart';

void main() {
  test('explains that local recognition is a request, not proof of offline use', () {
    expect(
      RhmVoiceRecognitionDisclosure.settingTitle,
      'طلب المعالجة الصوتية المحلية',
    );
    expect(
      RhmVoiceRecognitionDisclosure.settingSubtitle,
      contains('لا يضمن منع الاتصال بالشبكة'),
    );
    expect(
      RhmVoiceRecognitionDisclosure.settingSubtitle,
      contains('بعد فصل الإنترنت'),
    );
    expect(
      RhmVoiceRecognitionDisclosure.listeningRequested('ar-SA'),
      contains('لا يثبت هذا وحده أن الصوت بقي على الجهاز'),
    );
    expect(
      RhmVoiceRecognitionDisclosure.diagnosticsNote,
      contains('لا تعتبر المعالجة المحلية مؤكدة'),
    );
  });
}
