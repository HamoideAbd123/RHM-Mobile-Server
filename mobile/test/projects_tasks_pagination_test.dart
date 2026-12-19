import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rhm_mobile/api_client.dart';
import 'package:rhm_mobile/rhm_theme.dart';
import 'package:rhm_mobile/workspace/projects_screen.dart';
import 'package:rhm_mobile/workspace/tasks_screen.dart';

const _token = 'rhm_workspace_pagination_test_token_long_enough_123';

void main() {

  test('direct cursor page API client decodes project and task responses', () async {
    final requests = <http.Request>[];
    final api = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: _token,
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/projects/page') {
          return http.Response.bytes(
      utf8.encode(jsonEncode({
              'items': [
                {
                  'id': 'direct-project-1',
                  'name': 'مشروع API المباشر',
                  'description': null,
                  'status': 'active',
                },
              ],
              'has_more': false,
              'next_before': null,
            })),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
        }
        if (request.url.path == '/tasks/page') {
          return http.Response.bytes(
      utf8.encode(jsonEncode({
              'items': [
                {
                  'id': 'direct-task-1',
                  'project_id': 'direct-project-1',
                  'title': 'مهمة API المباشرة',
                  'description': null,
                  'status': 'open',
                  'priority': 'normal',
                },
              ],
              'has_more': false,
              'next_before': null,
            })),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
        }
        return http.Response('unexpected endpoint', 404);
      }),
    );

    final projects = await api.listProjectsPage();
    expect(projects.items.single.name, 'مشروع API المباشر');
    expect(projects.hasMore, isFalse);
    expect(projects.nextBefore, isNull);

    final tasks = await api.listTasksPage();
    expect(tasks.items.single.title, 'مهمة API المباشرة');
    expect(tasks.hasMore, isFalse);
    expect(tasks.nextBefore, isNull);
    expect(requests.map((request) => request.url.path).toList(), [
      '/projects/page',
      '/tasks/page',
    ]);
    api.close();
  });

  testWidgets('projects screen loads the next cursor page without duplicates', (
    tester,
  ) async {
    var pageCalls = 0;
    final seenRequests = <http.Request>[];
    final api = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: _token,
      httpClient: MockClient((request) async {
        seenRequests.add(request);
        pageCalls++;
        if (pageCalls == 1) {
          return http.Response.bytes(
      utf8.encode(jsonEncode({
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
            })),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
        }
        return http.Response.bytes(
      utf8.encode(jsonEncode({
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
          })),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
      }),
    );

    await tester.pumpWidget(MaterialApp(theme: RhmTheme.light, home: RhmProjectsScreen(api: api)));
    await tester.pumpAndSettle();
    expect(
      seenRequests,
      hasLength(1),
      reason: 'project page request diagnostics: ${seenRequests.join(' | ')}',
    );
    final firstRequest = seenRequests.single;
    expect(firstRequest.method, 'GET');
    expect(firstRequest.url.path, '/projects/page');
    expect(firstRequest.url.queryParameters['limit'], '50');
    expect(firstRequest.headers['authorization'], 'Bearer $_token');
    expect(
      find.textContaining('تعذر إكمال العملية.'),
      findsNothing,
      reason: 'project pagination screen reported an unexpected request error',
    );
    expect(find.text('المشروع الأول'), findsOneWidget);
    expect(find.text('المشروع الثاني'), findsNothing);
    expect(find.text('تحميل المزيد من المشاريع'), findsOneWidget);

    await tester.tap(find.text('تحميل المزيد من المشاريع'));
    await tester.pumpAndSettle();

    expect(find.text('المشروع الأول'), findsOneWidget);
    expect(find.text('المشروع الثاني'), findsOneWidget);
    expect(find.text('تحميل المزيد من المشاريع'), findsNothing);
    expect(pageCalls, 2);
    expect(seenRequests, hasLength(2));
    expect(seenRequests[1].url.queryParameters['before'], 'project-cursor-2');
    api.close();
  });

  testWidgets('tasks screen loads the next cursor page', (
    tester,
  ) async {
    var taskPageCalls = 0;
    final seenRequests = <http.Request>[];
    final api = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: _token,
      httpClient: MockClient((request) async {
        seenRequests.add(request);
        if (request.url.path == '/projects') {
          return http.Response.bytes(
      utf8.encode(jsonEncode([
              {
                'id': 'project-1',
                'name': 'مشروع الاختبار',
                'description': null,
                'status': 'active',
              },
            ])),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
        }
        taskPageCalls++;
        if (taskPageCalls == 1) {
          return http.Response.bytes(
      utf8.encode(jsonEncode({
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
            })),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
        }
        return http.Response.bytes(
      utf8.encode(jsonEncode({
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
          })),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
      }),
    );

    await tester.pumpWidget(MaterialApp(theme: RhmTheme.light, home: RhmTasksScreen(api: api)));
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
    final projectRequests = seenRequests.where((request) => request.url.path == '/projects').toList();
    final taskRequests = seenRequests.where((request) => request.url.path == '/tasks/page').toList();
    expect(projectRequests, hasLength(1));
    expect(projectRequests.single.url.queryParameters['limit'], '100');
    expect(projectRequests.single.headers['authorization'], 'Bearer $_token');
    expect(taskRequests, hasLength(2));
    expect(taskRequests.first.url.queryParameters.containsKey('before'), isFalse);
    expect(taskRequests.first.url.queryParameters.containsKey('project_name'), isFalse);
    expect(taskRequests.first.headers['authorization'], 'Bearer $_token');
    expect(taskRequests.last.url.queryParameters['before'], 'task-cursor-2');
    api.close();
  });
  testWidgets('ignores an old task page after changing project filter', (
    tester,
  ) async {
    final stalePage = Completer<http.Response>();
    var initialPageCalls = 0;
    final api = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: _token,
      httpClient: MockClient((request) async {
        if (request.url.path == '/projects') {
          return http.Response.bytes(
      utf8.encode(jsonEncode([
              {
                'id': 'project-1',
                'name': 'مشروع أول',
                'description': null,
                'status': 'active',
              },
              {
                'id': 'project-2',
                'name': 'مشروع ثان',
                'description': null,
                'status': 'active',
              },
            ])),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
        }
        if (request.url.path == '/tasks/page') {
          final projectName = request.url.queryParameters['project_name'];
          final cursor = request.url.queryParameters['before'];
          if (projectName == null && cursor == null) {
            initialPageCalls++;
            return http.Response.bytes(
      utf8.encode(jsonEncode({
                'items': [
                  {
                    'id': 'task-initial',
                    'project_id': 'project-1',
                    'title': 'مهمة الصفحة الأولى',
                    'description': null,
                    'status': 'open',
                    'priority': 'normal',
                  },
                ],
                'has_more': true,
                'next_before': 'cursor-old-project-scope',
              })),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
          }
          if (projectName == null && cursor != null) {
            return stalePage.future;
          }
          if (projectName == 'مشروع ثان') {
            return http.Response.bytes(
      utf8.encode(jsonEncode({
                'items': [
                  {
                    'id': 'task-new-scope',
                    'project_id': 'project-2',
                    'title': 'مهمة النطاق الجديد',
                    'description': null,
                    'status': 'open',
                    'priority': 'high',
                  },
                ],
                'has_more': false,
                'next_before': null,
              })),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
          }
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(MaterialApp(theme: RhmTheme.light, home: RhmTasksScreen(api: api)));
    await tester.pumpAndSettle();
    expect(initialPageCalls, 1);
    expect(find.text('مهمة الصفحة الأولى'), findsOneWidget);

    await tester.tap(find.text('تحميل المزيد من المهام'));
    await tester.pump();

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('مشروع ثان').last);
    await tester.pumpAndSettle();

    expect(find.text('مهمة النطاق الجديد'), findsOneWidget);
    stalePage.complete(
      http.Response.bytes(
      utf8.encode(jsonEncode({
          'items': [
            {
              'id': 'task-stale',
              'project_id': 'project-1',
              'title': 'نتيجة قديمة لا يجب عرضها',
              'description': null,
              'status': 'open',
              'priority': 'normal',
            },
          ],
          'has_more': false,
          'next_before': null,
        })),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    ),
    );
    await tester.pumpAndSettle();

    expect(find.text('مهمة الصفحة الأولى'), findsNothing);
    expect(find.text('مهمة النطاق الجديد'), findsOneWidget);
    expect(find.text('نتيجة قديمة لا يجب عرضها'), findsNothing);
    api.close();
  });

  testWidgets('keeps the project cursor after a failed refresh', (tester) async {
    var pageCalls = 0;
    final api = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: _token,
      httpClient: MockClient((request) async {
        pageCalls++;
        final cursor = request.url.queryParameters['before'];
        if (cursor == 'project-cursor-after-refresh') {
          return http.Response.bytes(
      utf8.encode(jsonEncode({
              'items': [
                {
                  'id': 'project-next',
                  'name': 'المشروع التالي',
                  'description': null,
                  'status': 'active',
                },
              ],
              'has_more': false,
              'next_before': null,
            })),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
        }
        if (pageCalls == 2) {
          return http.Response('{"detail":"temporarily unavailable"}', 503);
        }
        return http.Response.bytes(
      utf8.encode(jsonEncode({
            'items': [
              {
                'id': 'project-kept',
                'name': 'مشروع محفوظ',
                'description': null,
                'status': 'active',
              },
            ],
            'has_more': true,
            'next_before': 'project-cursor-after-refresh',
          })),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(theme: RhmTheme.light, home: RhmProjectsScreen(api: api)),
    );
    await tester.pumpAndSettle();
    expect(find.text('مشروع محفوظ'), findsOneWidget);

    await tester.tap(find.byTooltip('تحديث'));
    await tester.pumpAndSettle();
    expect(find.text('مشروع محفوظ'), findsOneWidget);
    expect(find.text('تحميل المزيد من المشاريع'), findsOneWidget);
    expect(find.textContaining('HTTP 503'), findsOneWidget);

    await tester.tap(find.text('تحميل المزيد من المشاريع'));
    await tester.pumpAndSettle();
    expect(find.text('مشروع محفوظ'), findsOneWidget);
    expect(find.text('المشروع التالي'), findsOneWidget);
    expect(pageCalls, 3);
    api.close();
  });

  testWidgets('does not show tasks from the previous project after a filter error', (
    tester,
  ) async {
    final api = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: _token,
      httpClient: MockClient((request) async {
        if (request.url.path == '/projects') {
          return http.Response.bytes(
      utf8.encode(jsonEncode([
              {
                'id': 'project-1',
                'name': 'مشروع أول',
                'description': null,
                'status': 'active',
              },
              {
                'id': 'project-2',
                'name': 'مشروع ثان',
                'description': null,
                'status': 'active',
              },
            ])),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
        }
        if (request.url.path == '/tasks/page') {
          final selectedProject = request.url.queryParameters['project_name'];
          if (selectedProject == 'مشروع ثان') {
            return http.Response('{"detail":"temporarily unavailable"}', 503);
          }
          return http.Response.bytes(
      utf8.encode(jsonEncode({
              'items': [
                {
                  'id': 'task-project-1',
                  'project_id': 'project-1',
                  'title': 'مهمة المشروع الأول',
                  'description': null,
                  'status': 'open',
                  'priority': 'normal',
                },
              ],
              'has_more': false,
              'next_before': null,
            })),
      200,
      ,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(theme: RhmTheme.light, home: RhmTasksScreen(api: api)),
    );
    await tester.pumpAndSettle();
    expect(find.text('مهمة المشروع الأول'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('مشروع ثان').last);
    await tester.pumpAndSettle();

    expect(find.text('مهمة المشروع الأول'), findsNothing);
    expect(find.text('لا توجد مهام'), findsOneWidget);
    expect(find.textContaining('HTTP 503'), findsOneWidget);
    api.close();
  });

  test('rejects continuation pages without a usable cursor', () {
    expect(
      () => RhmProjectPage.fromJson({
        'items': [],
        'has_more': true,
        'next_before': null,
      }),
      throwsA(isA<RhmApiException>()),
    );
    expect(
      () => RhmTaskPage.fromJson({
        'items': [],
        'has_more': true,
        'next_before': '',
      }),
      throwsA(isA<RhmApiException>()),
    );
  });



}
