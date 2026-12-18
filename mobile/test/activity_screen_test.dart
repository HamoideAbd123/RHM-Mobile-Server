import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rhm_mobile/api_client.dart';
import 'package:rhm_mobile/workspace/activity_screen.dart';

const _activityToken = 'rhm_activity_test_token_long_enough_for_validation';

void main() {
  testWidgets('shows redacted activity events and supports refresh', (tester) async {
    var requestCount = 0;
    final api = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: _activityToken,
      httpClient: MockClient((request) async {
        requestCount++;
        expect(request.url.path, '/activity');
        expect(request.headers['authorization'], 'Bearer $_activityToken');
        return http.Response(
          jsonEncode([
            {
              'id': 'event-1',
              'event_type': 'task',
              'actor': 'user',
              'action': 'task.updated',
              'entity_type': 'task',
              'entity_id': 'task-1',
              'created_at': '2026-12-17T12:00:00Z',
              'payload': {'changed_fields': ['priority', 'status']},
            },
          ]),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(home: RhmActivityScreen(api: api)),
    );
    await tester.pumpAndSettle();

    expect(find.text('النشاط'), findsOneWidget);
    expect(find.text('تحديث مهمة'), findsOneWidget);
    expect(find.textContaining('الحقول:'), findsOneWidget);
    expect(find.textContaining('priority'), findsNothing);
    expect(requestCount, 1);

    await tester.tap(find.byTooltip('تحديث'));
    await tester.pumpAndSettle();
    expect(requestCount, 2);
    api.close();
  });

  testWidgets('shows an empty state when the activity feed has no events', (tester) async {
    final api = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: _activityToken,
      httpClient: MockClient((request) async => http.Response('[]', 200)),
    );

    await tester.pumpWidget(
      MaterialApp(home: RhmActivityScreen(api: api)),
    );
    await tester.pumpAndSettle();

    expect(find.text('لا توجد أحداث بعد'), findsOneWidget);
    api.close();
  });
}
