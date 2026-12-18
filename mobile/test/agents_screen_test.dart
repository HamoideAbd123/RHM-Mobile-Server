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
  testWidgets('requires per-run confirmation before read-only project execution', (tester) async {
    const runId = 'run-readonly-1';
    const projectId = '00000000-0000-4000-8000-000000000001';
    var executionCalls = 0;
    Map<String, dynamic> currentRun = {
      'run_id': runId,
      'agent_id': 'agent-readonly',
      'project_id': projectId,
      'title': 'Summarize project context',
      'prompt': 'Summarize current project work',
      'status': 'planned',
      'can_execute': true,
    };
    final api = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: _token,
      httpClient: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer $_token');
        switch (request.url.path) {
          case '/agents':
            return http.Response(
              jsonEncode([
                {
                  'agent_id': 'agent-readonly',
                  'name': 'Project analyst',
                  'role': 'analyst',
                  'instructions': 'Summarize only.',
                  'capabilities': ['project.read'],
                  'allowed_tools': ['project.context'],
                  'enabled': true,
                },
              ]),
              200,
            );
          case '/projects':
            return http.Response(
              jsonEncode([
                {
                  'id': projectId,
                  'name': 'RHM',
                  'description': 'Personal AI workspace',
                  'status': 'active',
                },
              ]),
              200,
            );
          case '/agent-runs':
            return http.Response(jsonEncode([currentRun]), 200);
          case '/agent-approvals':
          case '/agent-plans':
            return http.Response('[]', 200);
          case '/agent-runs/$runId/execute':
            expect(request.method, 'POST');
            expect(jsonDecode(request.body), {'confirm': true});
            executionCalls++;
            currentRun = {
              ...currentRun,
              'status': 'completed',
              'can_execute': false,
              'result': 'The project has two open tasks.',
            };
            return http.Response(jsonEncode(currentRun), 200);
          default:
            return http.Response('{}', 404);
        }
      }),
    );

    await tester.pumpWidget(MaterialApp(home: RhmAgentsScreen(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الخطط'));
    await tester.pumpAndSettle();

    // The run cards follow the multi-agent plan form in a scrollable list.
    // Scroll into the run card before looking for its per-run execution action.
    await tester.scrollUntilVisible(
      find.text('تنفيذ قراءة آمنة'),
      420,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('تنفيذ قراءة آمنة'), findsOneWidget);
    await tester.tap(find.text('تنفيذ قراءة آمنة'));
    await tester.pumpAndSettle();

    expect(find.text('تأكيد تشغيل الوكيل — قراءة فقط'), findsOneWidget);
    expect(find.textContaining('لن ينفذ تغييرات'), findsOneWidget);
    expect(executionCalls, 0);

    await tester.tap(find.text('تأكيد التشغيل'));
    await tester.pumpAndSettle();

    expect(executionCalls, 1);
    expect(find.text('اكتمل تشغيل الوكيل'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('The project has two open tasks.'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();
    api.close();
  });

}
