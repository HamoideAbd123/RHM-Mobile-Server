import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rhm_mobile/api_client.dart';
import 'package:rhm_mobile/workspace/files_screen.dart';

const _token = 'rhm_files_test_token_long_enough_for_validation';

void main() {
  testWidgets('shows empty local files state and project filter', (tester) async {
    final requests = <String>[];
    final api = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: _token,
      httpClient: MockClient((request) async {
        requests.add(request.url.path);
        expect(request.headers['authorization'], 'Bearer $_token');
        if (request.url.path == '/files' || request.url.path == '/projects') {
          return http.Response(jsonEncode([]), 200);
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(MaterialApp(home: RhmFilesScreen(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('الملفات المحلية'), findsOneWidget);
    expect(find.text('لا توجد ملفات محفوظة'), findsOneWidget);
    expect(find.text('كل الملفات'), findsOneWidget);
    expect(find.text('رفع ملف'), findsWidgets);
    expect(requests, containsAll(['/files', '/projects']));
    api.close();
  });
}
