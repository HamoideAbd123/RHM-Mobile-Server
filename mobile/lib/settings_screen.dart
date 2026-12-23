import 'package:material_ui/material_ui.dart';

import 'api_client.dart';
import 'rhm_theme.dart';
import 'voice_recognition_disclosure.dart';
import 'workspace_shared.dart';

class RhmSettingsScreen extends StatelessWidget {
  const RhmSettingsScreen({
    super.key,
    required this.serverUrl,
    required this.connectionReady,
    required this.providers,
    required this.preferredProvider,
    required this.preferredModel,
    required this.locale,
    required this.offlineRecognition,
    required this.cloudFallbackEnabled,
    required this.themeMode,
    required this.onOpenConnectionSettings,
    required this.onOpenAndroidRuntime,
    required this.onOpenVoiceDiagnostics,
    required this.onOpenAudioLibrary,
    required this.onOpenAppUpdates,
    required this.onOpenDatabaseBackup,
    required this.onProviderChanged,
    required this.onModelChanged,
    required this.onLocaleChanged,
    required this.onOfflineRecognitionChanged,
    required this.onCloudFallbackChanged,
    required this.onThemeModeChanged,
    this.onRefreshProviders,
    required this.onConfigureCloudProviders,
  });

  final String serverUrl;
  final bool connectionReady;
  final List<RhmProviderInfo> providers;
  final String? preferredProvider;
  final String? preferredModel;
  final String locale;
  final bool offlineRecognition;
  final bool cloudFallbackEnabled;
  final ThemeMode themeMode;
  final VoidCallback onOpenConnectionSettings;
  final VoidCallback onOpenAndroidRuntime;
  final VoidCallback onOpenVoiceDiagnostics;
  final VoidCallback onOpenAudioLibrary;
  final VoidCallback onOpenAppUpdates;
  final VoidCallback onOpenDatabaseBackup;
  final VoidCallback? onRefreshProviders;
  final VoidCallback onConfigureCloudProviders;
  final ValueChanged<String?> onProviderChanged;
  final ValueChanged<String?> onModelChanged;
  final ValueChanged<String> onLocaleChanged;
  final ValueChanged<bool> onOfflineRecognitionChanged;
  final Future<bool> Function(bool enabled) onCloudFallbackChanged;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  Widget build(BuildContext context) {
    var selectedThemeMode = themeMode;
    var selectedCloudFallbackEnabled = cloudFallbackEnabled;
    final available = <RhmProviderInfo>[];
    final seenProviders = <String>{};
    for (final provider in providers) {
      if (provider.configured && seenProviders.add(provider.provider)) {
        // A provider can be configured while its model catalog is temporarily
        // unavailable. Keep it selectable so the UI reflects the stored
        // preference instead of suggesting that routing switched to automatic.
        available.add(provider);
      }
    }
    final selected = available.where((provider) => provider.provider == preferredProvider);
    final models = selected.isEmpty
        ? <String>[]
        : selected.first.models.toSet().toList(growable: false);
    final selectedProvider = available.any((provider) => provider.provider == preferredProvider)
        ? preferredProvider
        : null;

    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات RHM')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          const RhmSectionHeading(title: 'المظهر'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: StatefulBuilder(
                builder: (context, setThemeState) =>
                    DropdownButtonFormField<ThemeMode>(
                  initialValue: selectedThemeMode,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'سمة التطبيق',
                    helperText: 'تتطابق ألوان الهاتف مع نظام RHM على الويب.',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: ThemeMode.dark,
                      child: Text('داكن'),
                    ),
                    DropdownMenuItem(
                      value: ThemeMode.light,
                      child: Text('فاتح'),
                    ),
                    DropdownMenuItem(
                      value: ThemeMode.system,
                      child: Text('حسب إعدادات Android'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setThemeState(() => selectedThemeMode = value);
                    onThemeModeChanged(value);
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: RhmDesignTokens.spacing24),
          const RhmSectionHeading(title: 'الاتصال'),
          Card(
            child: ListTile(
              leading: Icon(
                connectionReady ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                color: connectionReady
                    ? Theme.of(context).extension<RhmUiTokens>()?.success ??
                        Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              title: Text(connectionReady ? 'الخادم متصل' : 'الخادم غير متصل'),
              subtitle: Text(serverUrl, textDirection: TextDirection.ltr),
              trailing: const Icon(Icons.chevron_left),
              onTap: onOpenConnectionSettings,
            ),
          ),
          const SizedBox(height: RhmDesignTokens.spacing24),
          const RhmSectionHeading(title: 'النظام المحلي'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.memory_outlined),
              title: const Text('مضيف Android المحلي'),
              subtitle: const Text('مراقبة وإدارة خادم RHM على هذا الهاتف، حتى دون اتصال حالي.'),
              trailing: const Icon(Icons.chevron_left),
              onTap: onOpenAndroidRuntime,
            ),
          ),
          const SizedBox(height: RhmDesignTokens.spacing24),
          const RhmSectionHeading(title: 'الذكاء الاصطناعي'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedProvider,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'المزوّد'),
                    items: [
                      const DropdownMenuItem<String>(
                        value: null,
                        child: Text('اختيار تلقائي من الخادم'),
                      ),
                      ...available.map(
                        (provider) => DropdownMenuItem<String>(
                          value: provider.provider,
                          child: Text(
                            provider.models.isEmpty
                                ? '${provider.displayName ?? provider.provider} · غير متاح مؤقتاً'
                                : provider.displayName ?? provider.provider,
                          ),
                        ),
                      ),
                    ],
                    onChanged: connectionReady ? onProviderChanged : null,
                  ),
                  const SizedBox(height: 12),

                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: onConfigureCloudProviders,
                      icon: const Icon(Icons.key_outlined),
                      label: const Text('إضافة مزوّد وإدارة المفاتيح'),
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: models.contains(preferredModel) ? preferredModel : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'النموذج'),
                    items: [
                      const DropdownMenuItem<String>(
                        value: null,
                        child: Text('اختيار تلقائي'),
                      ),
                      ...models.map(
                        (model) => DropdownMenuItem<String>(
                          value: model,
                          child: Text(model, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                    onChanged: connectionReady && selectedProvider != null ? onModelChanged : null,
                  ),
                  const Divider(height: 20),
                  StatefulBuilder(
                    builder: (context, setFallbackState) => SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('السماح بمزوّد بديل عند التعذّر'),
                      subtitle: const Text(
                        'عند تعطل المزوّد المختار، يمكن إرسال الطلب إلى مزوّد سحابي آخر محفوظ. قد تترتب تكلفة إضافية. هذا الخيار متوقف افتراضياً.',
                      ),
                      value: selectedCloudFallbackEnabled,
                      onChanged: (value) async {
                        final applied = await onCloudFallbackChanged(value);
                        if (!context.mounted) return;
                        setFallbackState(() {
                          selectedCloudFallbackEnabled =
                              applied ? value : cloudFallbackEnabled;
                        });
                        if (!applied) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('لم يتم تطبيق إعداد المزوّد البديل. احتُفظ بالإعداد السابق.'),
                            ),
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      onPressed: onRefreshProviders,
                      icon: const Icon(Icons.refresh),
                      label: const Text('تحديث قائمة المزوّدين والنماذج'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: RhmDesignTokens.spacing24),
          const RhmSectionHeading(title: 'الصوت'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: locale,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'لغة التعرّف والنطق'),
                    items: const [
                      DropdownMenuItem(value: 'ar-SA', child: Text('العربية')),
                      DropdownMenuItem(value: 'en-US', child: Text('English')),
                    ],
                    onChanged: (value) {
                      if (value != null) onLocaleChanged(value);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(RhmVoiceRecognitionDisclosure.settingTitle),
                    subtitle: const Text(RhmVoiceRecognitionDisclosure.settingSubtitle),
                    value: offlineRecognition,
                    onChanged: onOfflineRecognitionChanged,
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      onPressed: onOpenVoiceDiagnostics,
                      icon: const Icon(Icons.graphic_eq),
                      label: const Text('تشخيص الصوت'),
                    ),
                  ),
                  const Divider(height: 20),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.library_music_outlined),
                    title: const Text('مكتبة التسجيلات الصوتية'),
                    subtitle: const Text('تسجيلات محلية مع التشغيل والإلغاء والحذف.'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: onOpenAudioLibrary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: RhmDesignTokens.spacing24),
          const RhmSectionHeading(title: 'البيانات والنسخ الاحتياطي'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.enhanced_encryption_outlined),
              title: const Text('النسخ الاحتياطي والاستعادة'),
              subtitle: const Text('تصدير SQLite واستعادتها من ملف مشفّر بكلمة مرور.'),
              trailing: const Icon(Icons.chevron_left),
              onTap: onOpenDatabaseBackup,
            ),
          ),
          const SizedBox(height: RhmDesignTokens.spacing24),
          const RhmSectionHeading(title: 'التحديثات'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.system_update_alt),
              title: const Text('التحديثات التلقائية والاختبار'),
              subtitle: const Text('التحكم في الفحص التلقائي، ومعرفة الإصدار الحالي، واختبار الاتصال والإشعارات وتنزيل التحديث.'),
              trailing: const Icon(Icons.chevron_left),
              onTap: onOpenAppUpdates,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'لا تُعرض رموز الوصول أو مفاتيح المزوّدين داخل هذه الصفحة. تبقى بيانات الاعتماد محفوظة في التخزين الآمن على الهاتف أو في إعدادات الخادم.',
            style: TextStyle(fontSize: 12, height: 1.6, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
