import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rhm_mobile/api_client.dart';
import 'package:rhm_mobile/workspace/projects_screen.dart';
import 'package:rhm_mobile/workspace/tasks_screen.dart';

const _token = 'rhm_workspace_pagination_test_token_long_enough_123';

void main() {
  testWidgets('projects screen loads the next cursor page without duplicates', (
    tester,
  ) async {
    var pageCalls = 0;
    final api = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: _token,
      httpClient: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer $_token');
        expect(request.url.path, '/projects/page');
        expect(request.url.queryParameters['limit'], '50');
        pageCalls++;
        if (pageCalls == 1) {
          expect(request.url.queryParameters.containsKey('before'), isFalse);
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'project-1',
                  'name': 'المشروع الأول',
                  'description': null,
                  'status': 'active',
                },
              ],
              'has_more': true,
              'next_before': 'project-cursor-2',
            }),
            200,
          );
        }
        expect(request.url.queryParameters['before'], 'project-cursor-2');
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 'project-2',
                'name': 'المشروع الثاني',
                'description': null,
                'status': 'active',
              },
            ],
            'has_more': false,
            'next_before': null,
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(MaterialApp(home: RhmProjectsScreen(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('المشروع الأول'), findsOneWidget);
    expect(find.text('المشروع الثاني'), findsNothing);
    expect(find.text('تحميل المزيد من المشاريع'), findsOneWidget);

    await tester.tap(find.text('تحميل المزيد من المشاريع'));
    await tester.pumpAndSettle();

    expect(find.text('المشروع الأول'), findsOneWidget);
    expect(find.text('المشروع الثاني'), findsOneWidget);
    expect(find.text('تحميل المزيد من المشاريع'), findsNothing);
    expect(pageCalls, 2);
    api.close();
  });

  testWidgets('tasks screen loads more items while preserving project filter', (
    tester,
  ) async {
    var taskPageCalls = 0;
    final api = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: _token,
      httpClient: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer $_token');
        if (request.url.path == '/projects') {
          expect(request.url.queryParameters['limit'], '100');
          return http.Response(
            jsonEncode([
              {
                'id': 'project-1',
                'name': 'مشروع الاختبار',
                'description': null,
                'status': 'active',
              },
            ]),
            200,
          );
        }
        expect(request.url.path, '/tasks/page');
        expect(request.url.queryParameters['project_name'], 'مشروع الاختبار');
        taskPageCalls++;
        if (taskPageCalls == 1) {
          expect(request.url.queryParameters.containsKey('before'), isFalse);
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'task-1',
                  'project_id': 'project-1',
                  'title': 'المهمة الأولى',
                  'description': null,
                  'status': 'open',
                  'priority': 'normal',
                },
              ],
              'has_more': true,
              'next_before': 'task-cursor-2',
            }),
            200,
          );
        }
        expect(request.url.queryParameters['before'], 'task-cursor-2');
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 'task-2',
                'project_id': 'project-1',
                'title': 'المهمة الثانية',
                'description': null,
                'status': 'open',
                'priority': 'high',
              },
            ],
            'has_more': false,
            'next_before': null,
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(MaterialApp(home: RhmTasksScreen(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('المهمة الأولى'), findsOneWidget);
    expect(find.text('المهمة الثانية'), findsNothing);
    expect(find.text('تحميل المزيد من المهام'), findsOneWidget);

    await tester.tap(find.text('تحميل المزيد من المهام'));
    await tester.pumpAndSettle();

    expect(find.text('المهمة الأولى'), findsOneWidget);
    expect(find.text('المهمة الثانية'), findsOneWidget);
    expect(find.text('تحميل المزيد من المهام'), findsNothing);
    expect(taskPageCalls, 2);
    api.close();
  });
}
