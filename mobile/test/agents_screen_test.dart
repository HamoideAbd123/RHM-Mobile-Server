import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rhm_mobile/api_client.dart';
import 'package:rhm_mobile/workspace/agents_screen.dart';

const _token = 'rhm_agents_test_token_long_enough_for_validation';

void main() {
  testWidgets('shows agent profiles, plans and approval tabs when stores are empty', (tester) async {
    final requestedPaths = <String>[];
    final api = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: _token,
      httpClient: MockClient((request) async {
        requestedPaths.add(request.url.path);
        expect(request.headers['authorization'], 'Bearer $_token');
        if (const {
          '/agents',
          '/projects',
          '/agent-runs',
          '/agent-approvals',
          '/agent-plans',
        }.contains(request.url.path)) {
          return http.Response('[]', 200);
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(MaterialApp(home: RhmAgentsScreen(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('الوكلاء والموافقات'), findsOneWidget);
    expect(find.text('إنشاء ملف وكيل'), findsOneWidget);
    expect(find.text('الخطط المحفوظة'), findsNothing);
    expect(find.text('لا توجد ملفات وكلاء محفوظة.'), findsOneWidget);
    expect(requestedPaths, containsAll([
      '/agents',
      '/projects',
      '/agent-runs',
      '/agent-approvals',
      '/agent-plans',
    ]));

    await tester.tap(find.text('الخطط'));
    await tester.pumpAndSettle();
    expect(find.text('إنشاء خطة متعددة الوكلاء'), findsOneWidget);

    await tester.tap(find.text('الموافقات'));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد طلبات مراجعة بعد.'), findsOneWidget);
    api.close();
  });
}
