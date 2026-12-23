import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rhm_mobile/api_client.dart';
import 'package:rhm_mobile/settings_screen.dart';
import 'package:rhm_mobile/voice_recognition_disclosure.dart';

void main() {
  testWidgets('settings remain accessible when the backend is offline', (tester) async {
    var connectionOpened = false;
    var voiceDiagnosticsOpened = false;
    var audioLibraryOpened = false;
    var appUpdateSettingsOpened = false;
    var backupSettingsOpened = false;
    ThemeMode? selectedThemeMode;
    var fallbackEnabled = false;

    await tester.pumpWidget(
      MaterialApp(
        home: RhmSettingsScreen(
          serverUrl: 'http://127.0.0.1:8765',
          connectionReady: false,
          providers: const [],
          preferredProvider: null,
          preferredModel: null,
          locale: 'ar-SA',
          offlineRecognition: false,
          cloudFallbackEnabled: false,
          themeMode: ThemeMode.dark,
          onOpenConnectionSettings: () => connectionOpened = true,
          onConfigureCloudProviders: () {},
          onOpenAndroidRuntime: () {},
          onOpenVoiceDiagnostics: () => voiceDiagnosticsOpened = true,
          onOpenAudioLibrary: () => audioLibraryOpened = true,
          onOpenAppUpdates: () => appUpdateSettingsOpened = true,
          onOpenDatabaseBackup: () => backupSettingsOpened = true,
          onProviderChanged: (_) {},
          onModelChanged: (_) {},
          onLocaleChanged: (_) {},
          onOfflineRecognitionChanged: (_) {},
          onCloudFallbackChanged: (value) async {
            fallbackEnabled = value;
            return true;
          },
          onThemeModeChanged: (value) => selectedThemeMode = value,
        ),
      ),
    );

    expect(find.text('إعدادات RHM'), findsOneWidget);
    expect(find.text('الخادم غير متصل'), findsOneWidget);
    expect(find.text('http://127.0.0.1:8765'), findsOneWidget);
    expect(find.text('سمة التطبيق'), findsOneWidget);
    expect(find.text('تتطابق ألوان الهاتف مع نظام RHM على الويب.'), findsOneWidget);
    expect(find.text('داكن'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<ThemeMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('فاتح').last);
    await tester.pumpAndSettle();
    expect(selectedThemeMode, ThemeMode.light);

    await tester.tap(find.text('الخادم غير متصل'));
    expect(connectionOpened, isTrue);

    final settingsScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text(RhmVoiceRecognitionDisclosure.settingTitle),
      240,
      scrollable: settingsScrollable,
    );
    expect(find.text(RhmVoiceRecognitionDisclosure.settingTitle), findsOneWidget);
    expect(find.text(RhmVoiceRecognitionDisclosure.settingSubtitle), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('تشخيص الصوت'),
      180,
      scrollable: settingsScrollable,
    );
    await tester.ensureVisible(find.text('تشخيص الصوت'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تشخيص الصوت'));
    expect(voiceDiagnosticsOpened, isTrue);

    await tester.scrollUntilVisible(
      find.text('مكتبة التسجيلات الصوتية'),
      180,
      scrollable: settingsScrollable,
    );
    await tester.ensureVisible(find.text('مكتبة التسجيلات الصوتية'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مكتبة التسجيلات الصوتية'));
    expect(audioLibraryOpened, isTrue);

    await tester.scrollUntilVisible(
      find.text('التحديثات التلقائية والاختبار'),
      180,
      scrollable: settingsScrollable,
    );
    await tester.ensureVisible(find.text('التحديثات التلقائية والاختبار'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('التحديثات التلقائية والاختبار'));
    expect(appUpdateSettingsOpened, isTrue);

    await tester.scrollUntilVisible(
      find.text('النسخ الاحتياطي والاستعادة'),
      180,
      scrollable: settingsScrollable,
    );
    await tester.ensureVisible(find.text('النسخ الاحتياطي والاستعادة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('النسخ الاحتياطي والاستعادة'));
    expect(backupSettingsOpened, isTrue);

    final fallbackSwitch = find.ancestor(
      of: find.text('السماح بمزوّد بديل عند التعذّر'),
      matching: find.byType(SwitchListTile),
    );
    await tester.scrollUntilVisible(
      fallbackSwitch,
      180,
      scrollable: settingsScrollable,
    );
    await tester.pumpAndSettle();
    await tester.tap(fallbackSwitch);
    await tester.pumpAndSettle();
    expect(fallbackEnabled, isTrue);
  });

  testWidgets('keeps a configured provider visible while its model catalog is unavailable', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: RhmSettingsScreen(
          serverUrl: 'http://127.0.0.1:8765',
          connectionReady: true,
          providers: const [
            RhmProviderInfo('gemini', 'timeout', true, []),
          ],
          preferredProvider: 'gemini',
          preferredModel: null,
          locale: 'ar-SA',
          offlineRecognition: false,
          cloudFallbackEnabled: false,
          themeMode: ThemeMode.dark,
          onOpenConnectionSettings: () {},
          onOpenAndroidRuntime: () {},
          onOpenVoiceDiagnostics: () {},
          onOpenAudioLibrary: () {},
          onOpenAppUpdates: () {},
          onOpenDatabaseBackup: () {},
          onProviderChanged: (_) {},
          onModelChanged: (_) {},
          onLocaleChanged: (_) {},
          onOfflineRecognitionChanged: (_) {},
          onCloudFallbackChanged: (_) async => true,
          onThemeModeChanged: (_) {},
          onConfigureCloudProviders: () {},
        ),
      ),
    );

    expect(find.text('gemini · غير متاح مؤقتاً'), findsOneWidget);
  });
}
