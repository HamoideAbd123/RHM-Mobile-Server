import 'package:material_ui/material_ui.dart';

import 'api_client.dart';
import 'rhm_theme.dart';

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
    required this.themeMode,
    required this.onOpenConnectionSettings,
    required this.onOpenAndroidRuntime,
    required this.onOpenVoiceDiagnostics,
    required this.onOpenAudioLibrary,
    required this.onCheckAppUpdates,
    required this.onProviderChanged,
    required this.onModelChanged,
    required this.onLocaleChanged,
    required this.onOfflineRecognitionChanged,
    required this.onThemeModeChanged,
    this.onRefreshProviders,
    required this.onConfigureCloudProviders,
    required this.testingProvider,
    required this.onTestProvider,
  });

  final String serverUrl;
  final bool connectionReady;
  final List<RhmProviderInfo> providers;
  final String? preferredProvider;
  final String? preferredModel;
  final String locale;
  final bool offlineRecognition;
  final ThemeMode themeMode;
  final VoidCallback onOpenConnectionSettings;
  final VoidCallback onOpenAndroidRuntime;
  final VoidCallback onOpenVoiceDiagnostics;
  final VoidCallback onOpenAudioLibrary;
  final VoidCallback onCheckAppUpdates;
  final Future<List<RhmProviderInfo>> Function()? onRefreshProviders;
  final VoidCallback onConfigureCloudProviders;
  final bool testingProvider;
  final Future<void> Function() onTestProvider;
  final ValueChanged<String?> onProviderChanged;
  final ValueChanged<String?> onModelChanged;
  final ValueChanged<String> onLocaleChanged;
  final ValueChanged<bool> onOfflineRecognitionChanged;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  Widget build(BuildContext context) {
    var selectedThemeMode = themeMode;
    var providerCatalog = List<RhmProviderInfo>.of(providers);
    var selectedProvider = preferredProvider;
    var selectedModel = preferredModel;
    var providerRefreshRunning = false;
    var providerTestRunning = testingProvider;

    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات RHM')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          const Text('المظهر', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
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
          const SizedBox(height: 18),
          const Text('الاتصال', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          Card(
            child: ListTile(
              leading: Icon(
                connectionReady ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                color: connectionReady
                    ? Theme.of(context).extension<RhmUiTokens>()!.success
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              title: Text(connectionReady ? 'الخادم متصل' : 'الخادم غير متصل'),
              subtitle: Text(serverUrl, textDirection: TextDirection.ltr),
              trailing: const Icon(Icons.chevron_left),
              onTap: onOpenConnectionSettings,
            ),
          ),
          const SizedBox(height: 18),
          const Text('النظام المحلي', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          Card(
            child: ListTile(
              leading: const Icon(Icons.memory_outlined),
              title: const Text('مضيف Android المحلي'),
              subtitle: const Text('مراقبة وإدارة خادم RHM على هذا الهاتف، حتى دون اتصال حالي.'),
              trailing: const Icon(Icons.chevron_left),
              onTap: onOpenAndroidRuntime,
            ),
          ),
          const SizedBox(height: 18),
          const Text('الذكاء الاصطناعي', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: StatefulBuilder(
                builder: (context, setProviderState) {
                  final available = <RhmProviderInfo>[];
                  final seenProviders = <String>{};
                  for (final provider in providerCatalog) {
                    if (provider.configured &&
                        provider.models.isNotEmpty &&
                        seenProviders.add(provider.provider)) {
                      available.add(provider);
                    }
                  }
                  if (!available.any(
                    (provider) => provider.provider == selectedProvider,
                  )) {
                    selectedProvider = null;
                    selectedModel = null;
                  }
                  final selected = available.where(
                    (provider) => provider.provider == selectedProvider,
                  );
                  final models = selected.isEmpty
                      ? <String>[]
                      : selected.first.models.toSet().toList(growable: false);
                  return Column(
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
                          child: Text(provider.provider),
                        ),
                      ),
                    ],
                    onChanged: connectionReady
                        ? (value) {
                            setProviderState(() {
                              selectedProvider = value;
                              selectedModel = null;
                            });
                            onProviderChanged(value);
                          }
                        : null,
                  ),
                  const SizedBox(height: 12),

                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: onConfigureCloudProviders,
                      icon: const Icon(Icons.key_outlined),
                      label: const Text('إدارة مفاتيح المزوّدين السحابيين'),
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    key: ValueKey('model-$selectedProvider'),
                    initialValue: models.contains(selectedModel) ? selectedModel : null,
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
                    onChanged: connectionReady && selectedProvider != null
                        ? (value) {
                            setProviderState(() => selectedModel = value);
                            onModelChanged(value);
                          }
                        : null,
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      onPressed: onRefreshProviders == null || providerRefreshRunning
                          ? null
                          : () async {
                              setProviderState(
                                () => providerRefreshRunning = true,
                              );
                              try {
                                final refreshed = await onRefreshProviders!();
                                if (!context.mounted) return;
                                setProviderState(() {
                                  providerCatalog = refreshed;
                                  if (!refreshed.any(
                                    (provider) =>
                                        provider.provider == selectedProvider &&
                                        provider.configured &&
                                        provider.models.isNotEmpty,
                                  )) {
                                    selectedProvider = null;
                                    selectedModel = null;
                                  }
                                });
                              } catch (_) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('تعذر تحديث قائمة المزوّدين. تحقق من اتصال الخادم ثم أعد المحاولة.'),
                                    ),
                                  );
                                }
                              } finally {
                                if (context.mounted) {
                                  setProviderState(
                                    () => providerRefreshRunning = false,
                                  );
                                }
                              }
                            },
                      icon: providerRefreshRunning
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh),
                      label: Text(
                        providerRefreshRunning
                            ? 'جارٍ تحديث المزوّدين والنماذج…'
                            : 'تحديث قائمة المزوّدين والنماذج',
                      ),
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: connectionReady &&
                              selectedProvider != null &&
                              !providerTestRunning
                          ? () async {
                              setProviderState(() => providerTestRunning = true);
                              try {
                                await onTestProvider();
                              } finally {
                                if (context.mounted) {
                                  setProviderState(
                                    () => providerTestRunning = false,
                                  );
                                }
                              }
                            }
                          : null,
                      icon: providerTestRunning
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.verified_user_outlined),
                      label: Text(
                        providerTestRunning
                            ? 'جارٍ اختبار اتصال المزوّد…'
                            : 'اختبار اتصال المزوّد المحدد',
                      ),
                    ),
                  ),
                  const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'يرسل الاختبار طلباً قصيراً إلى المزوّد دون إنشاء محادثة أو حفظ رسالة، وقد يستهلك قدراً بسيطاً من رصيد API.',
                      textAlign: TextAlign.start,
                    ),
                  ),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Text('الصوت', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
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
                    title: const Text('التعرّف دون اتصال'),
                    subtitle: const Text('يتطلب محرك تعرّف وحزمة لغة محلية على الهاتف.'),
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
          const SizedBox(height: 18),
          const Text('التحديثات', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          Card(
            child: ListTile(
              leading: const Icon(Icons.system_update_alt),
              title: const Text('فحص تحديثات تطبيق RHM'),
              subtitle: const Text('يتطلب اتصال التطبيق بخادم RHM.'),
              trailing: const Icon(Icons.chevron_left),
              onTap: connectionReady ? onCheckAppUpdates : null,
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
