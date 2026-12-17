import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rhm_mobile/settings_screen.dart';

void main() {
  testWidgets('provider selection enables live verification in settings', (tester) async {
    String? selectedProvider;
    String? selectedModel;
    var testCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: RhmSettingsScreen(
          serverUrl: 'http://127.0.0.1:8765',
          connectionReady: true,
          providers: const [],
          preferredProvider: null,
          preferredModel: null,
          locale: 'ar-SA',
          offlineRecognition: false,
          themeMode: ThemeMode.dark,
          onOpenConnectionSettings: () {},
          onConfigureCloudProviders: () {},
          onRefreshProviders: () async => const [
            RhmProviderInfo(
              'gemini',
              'configured_unverified',
              true,
              ['gemini-3.8-flash'],
            ),
          ],
          testingProvider: false,
          onTestProvider: () async {
            testCalls++;
          },
          onOpenAndroidRuntime: () {},
          onOpenVoiceDiagnostics: () {},
          onOpenAudioLibrary: () {},
          onCheckAppUpdates: () {},
          onProviderChanged: (value) => selectedProvider = value,
          onModelChanged: (value) => selectedModel = value,
          onLocaleChanged: (_) {},
          onOfflineRecognitionChanged: (_) {},
          onThemeModeChanged: (_) {},
        ),
      ),
    );

    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('تحديث قائمة المزوّدين والنماذج'),
      200,
      scrollable: scrollable,
    );
    await tester.tap(find.text('تحديث قائمة المزوّدين والنماذج'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byType(DropdownButtonFormField<String>).first,
      200,
      scrollable: scrollable,
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('gemini').last);
    await tester.pumpAndSettle();

    expect(selectedProvider, 'gemini');
    expect(find.text('اختبار اتصال المزوّد المحدد'), findsOneWidget);
    expect(
      tester.widget<TextButton>(
        find.ancestor(
          of: find.text('اختبار اتصال المزوّد المحدد'),
          matching: find.byType(TextButton),
        ).first,
      ).onPressed,
      isNotNull,
    );

    await tester.ensureVisible(find.text('اختبار اتصال المزوّد المحدد'));
    await tester.tap(find.text('اختبار اتصال المزوّد المحدد'));
    await tester.pumpAndSettle();

    expect(testCalls, 1);
    expect(selectedModel, isNull);
  });

  testWidgets('settings remain accessible when the backend is offline', (tester) async {
    var connectionOpened = false;
    var voiceDiagnosticsOpened = false;
    var audioLibraryOpened = false;
    ThemeMode? selectedThemeMode;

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
          themeMode: ThemeMode.dark,
          onOpenConnectionSettings: () => connectionOpened = true,
          onConfigureCloudProviders: () {},
          testingProvider: false,
          onTestProvider: () async {},
          onOpenAndroidRuntime: () {},
          onOpenVoiceDiagnostics: () => voiceDiagnosticsOpened = true,
          onOpenAudioLibrary: () => audioLibraryOpened = true,
          onCheckAppUpdates: () {},
          onProviderChanged: (_) {},
          onModelChanged: (_) {},
          onLocaleChanged: (_) {},
          onOfflineRecognitionChanged: (_) {},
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
      find.text('التعرّف دون اتصال'),
      240,
      scrollable: settingsScrollable,
    );
    expect(find.text('التعرّف دون اتصال'), findsOneWidget);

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
  });
}
