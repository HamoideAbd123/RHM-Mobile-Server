import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rhm_mobile/api_models.dart';
import 'package:rhm_mobile/provider_management_dialog.dart';

List<RhmProviderInfo> _providers() => const [
      RhmProviderInfo('gemini', 'available', true, ['gemini-chat']),
      RhmProviderInfo('openai', 'not_configured', false, []),
      RhmProviderInfo('deepseek', 'available', true, ['deepseek-flash']),
    ];

Future<String?> _openDialog(
  WidgetTester tester, {
  List<RhmProviderInfo>? providers,
  List<Map<String, String>> custom = const [],
}) async {
  Future<String?>? result;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () {
                result = showDialog<String>(
                  context: context,
                  builder: (_) => RhmProviderManagementDialog(
                    builtInProviders: providers ?? _providers(),
                    customProviders: custom,
                  ),
                );
              },
              child: const Text('Open provider management'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open provider management'));
  await tester.pumpAndSettle();
  return Future<String?>.value(null);
}

void main() {
  testWidgets('shows built-in provider state without displaying secrets', (tester) async {
    Future<String?>? result;
    final custom = [
      {
        'provider_id': 'custom_acme',
        'display_name': 'Acme AI',
        'base_url': 'https://api.acme.example/v1',
      },
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  result = showDialog<String>(
                    context: context,
                    builder: (_) => RhmProviderManagementDialog(
                      builtInProviders: _providers(),
                      customProviders: custom,
                    ),
                  );
                },
                child: const Text('Open provider management'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open provider management'));
    await tester.pumpAndSettle();

    expect(find.text('إدارة مزوّدي الذكاء الاصطناعي'), findsOneWidget);
    expect(find.text('Google Gemini'), findsOneWidget);
    expect(find.text('OpenAI'), findsOneWidget);
    expect(find.text('DeepSeek'), findsOneWidget);
    expect(find.text('مفتاح محفوظ • الاتصال متاح'), findsNWidgets(2));
    expect(find.text('لا يوجد مفتاح محفوظ'), findsOneWidget);
    expect(find.text('Acme AI'), findsOneWidget);
    expect(find.text('https://api.acme.example/v1'), findsOneWidget);
    expect(find.text('test-provider-secret-value'), findsNothing);
    expect(find.text('test-openai-secret-value'), findsNothing);
    expect(find.text('test-deepseek-secret-value'), findsNothing);
    expect(result, isNotNull);
  });

  testWidgets('allows the user to replace a built-in provider key', (tester) async {
    late Future<String?> result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  result = showDialog<String>(
                    context: context,
                    builder: (_) => RhmProviderManagementDialog(
                      builtInProviders: _providers(),
                      customProviders: const [],
                    ),
                  );
                },
                child: const Text('Open provider management'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open provider management'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('إدارة مفتاح Google Gemini'));
    await tester.pumpAndSettle();
    expect(find.text('تغيير مفتاح API'), findsOneWidget);
    await tester.tap(find.text('تغيير مفتاح API'));
    await tester.pumpAndSettle();

    expect(await result, 'rotate_builtin:gemini');
  });

  testWidgets('allows the user to remove a built-in provider key', (tester) async {
    late Future<String?> result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  result = showDialog<String>(
                    context: context,
                    builder: (_) => RhmProviderManagementDialog(
                      builtInProviders: _providers(),
                      customProviders: const [],
                    ),
                  );
                },
                child: const Text('Open provider management'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open provider management'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('إدارة مفتاح Google Gemini'));
    await tester.pumpAndSettle();
    expect(find.text('حذف المفتاح'), findsOneWidget);
    await tester.tap(find.text('حذف المفتاح'));
    await tester.pumpAndSettle();

    expect(await result, 'remove_builtin:gemini');
  });
}
