import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rhm_mobile/database_backup_screen.dart';

Future<void> _pumpBackupScreen(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: RhmDatabaseBackupScreen(
        onRuntimeRecovered: () async {},
      ),
    ),
  );
}

void main() {
  testWidgets('explains that restore replaces SQLite and local files', (tester) async {
    await _pumpBackupScreen(tester);

    expect(find.text('النسخ الاحتياطي والاستعادة'), findsOneWidget);
    expect(find.text('نسخة محلية مشفّرة'), findsOneWidget);
    expect(find.text('استعادة ملف .rhmbak'), findsOneWidget);
    expect(
      find.textContaining('قاعدة SQLite وجميع الملفات المحلية'),
      findsOneWidget,
    );
    expect(
      find.textContaining('أي تغييرات أو ملفات أُضيفت بعد إنشاء النسخة'),
      findsOneWidget,
    );
  });

  testWidgets('rejects a short passphrase before starting export', (tester) async {
    var recoveryCalled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: RhmDatabaseBackupScreen(
          onRuntimeRecovered: () async => recoveryCalled = true,
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).at(0), 'too-short');
    await tester.enterText(find.byType(TextField).at(1), 'too-short');
    await tester.ensureVisible(find.text('إنشاء نسخة احتياطية'));
    await tester.tap(find.text('إنشاء نسخة احتياطية'));
    await tester.pump();

    expect(find.text('استخدم كلمة مرور طويلة لا تقل عن 12 حرفاً.'), findsOneWidget);
    expect(recoveryCalled, isFalse);
  });

  testWidgets('rejects a mismatched passphrase confirmation before export', (tester) async {
    var recoveryCalled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: RhmDatabaseBackupScreen(
          onRuntimeRecovered: () async => recoveryCalled = true,
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).at(0), 'correct horse battery staple');
    await tester.enterText(find.byType(TextField).at(1), 'different passphrase here');
    await tester.ensureVisible(find.text('إنشاء نسخة احتياطية'));
    await tester.tap(find.text('إنشاء نسخة احتياطية'));
    await tester.pump();

    expect(find.text('كلمتا المرور غير متطابقتين.'), findsOneWidget);
    expect(recoveryCalled, isFalse);
  });
}
