import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rhm_mobile/database_backup_screen.dart';

void main() {
  testWidgets('explains encrypted local backups and exposes export/restore controls', (tester) async {
    var recovered = false;
    await tester.pumpWidget(
      MaterialApp(
        home: RhmDatabaseBackupScreen(
          onRuntimeRecovered: () async => recovered = true,
        ),
      ),
    );

    expect(find.text('النسخ الاحتياطي والاستعادة'), findsOneWidget);
    expect(find.text('نسخة محلية مشفّرة'), findsOneWidget);
    expect(find.text('كلمة مرور النسخة'), findsOneWidget);
    expect(find.text('تأكيد كلمة المرور'), findsOneWidget);
    expect(find.text('إنشاء نسخة احتياطية'), findsOneWidget);
    expect(find.text('استعادة ملف .rhmbak'), findsOneWidget);
    expect(
      find.textContaining('لا تُضمّن مفاتيح مزوّدي الذكاء الاصطناعي'),
      findsOneWidget,
    );
    expect(recovered, isFalse);
  });
}
