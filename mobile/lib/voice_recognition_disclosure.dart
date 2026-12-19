/// User-facing wording for Android speech-recognition privacy boundaries.
///
/// The `onDevice` flag is a request to the installed recognition service.
/// An installed locale or successful initialize() call does not prove that
/// microphone audio stayed on the device.
abstract final class RhmVoiceRecognitionDisclosure {
  static const settingTitle = 'طلب المعالجة الصوتية المحلية';

  static const settingSubtitle =
      'يطلب RHM من خدمة Android معالجة الصوت محليًا عند دعمها. هذا الخيار لا يضمن منع الاتصال بالشبكة؛ اختبر بعد فصل الإنترنت قبل استخدامه للمحتوى الحساس.';

  static String listeningRequested(String localeId) =>
      'استمع RHM الآن مع طلب المعالجة المحلية ($localeId). لا يثبت هذا وحده أن الصوت بقي على الجهاز؛ راجع النص قبل الإرسال.';

  static const diagnosticsNote =
      'ملاحظة الخصوصية: ظهور اللغة في القائمة أو جاهزية خدمة التعرف لا يثبت أن الصوت سيُعالج دون إنترنت. خيار onDevice طلب من خدمة Android، وقد يكون تفضيلًا فقط في بعض الإصدارات القديمة. لا تعتبر المعالجة المحلية مؤكدة قبل اختبارها عمليًا بعد فصل الإنترنت. لا يضمّن RHM نموذج تعرف صوتي داخل APK.';
}
