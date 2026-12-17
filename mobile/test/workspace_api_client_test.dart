import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rhm_mobile/api_client.dart';

const testToken = 'rhm_workspace_test_token_with_more_than_32_chars';

void main() {
  test('lists persistent conversations with authenticated requests', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.url.path, '/conversations');
        expect(request.url.queryParameters['limit'], '50');
        expect(request.headers['authorization'], 'Bearer $testToken');
        return http.Response(
          jsonEncode([
            {
              'id': 'conversation-1',
              'title': 'RHM mobile',
              'project_name': null,
              'created_at': '2026-11-07T00:00:00Z',
              'updated_at': '2026-11-07T00:01:00Z',
            },
          ]),
          200,
        );
      }),
    );

    final items = await client.listConversations();
    expect(items, hasLength(1));
    expect(items.single.id, 'conversation-1');
    expect(items.single.title, 'RHM mobile');
    client.close();
  });

  test('creates a persistent conversation', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/conversations');
        expect(request.headers['authorization'], 'Bearer $testToken');
        expect(jsonDecode(request.body), {'title': 'New thread'});
        return http.Response(
          jsonEncode({
            'id': 'conversation-2',
            'title': 'New thread',
            'project_name': null,
            'created_at': '2026-11-07T00:00:00Z',
            'updated_at': '2026-11-07T00:00:00Z',
          }),
          201,
        );
      }),
    );

    final conversation = await client.createConversation(title: 'New thread');
    expect(conversation.id, 'conversation-2');
    client.close();
  });

  test('loads message history and pagination cursor', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.url.path, '/conversations/conversation-1/messages');
        expect(request.url.queryParameters['before'], 'message-cursor');
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 'message-1',
                'conversation_id': 'conversation-1',
                'role': 'assistant',
                'content': 'Saved reply',
                'provider': 'gemini',
                'model': 'gemini-3.6-flash',
                'created_at': '2026-11-07T00:01:00Z',
              },
            ],
            'has_more': true,
            'next_before': 'message-1',
          }),
          200,
        );
      }),
    );

    final page = await client.listConversationMessages(
      'conversation-1',
      before: 'message-cursor',
    );
    expect(page.items.single.content, 'Saved reply');
    expect(page.hasMore, isTrue);
    expect(page.nextBefore, 'message-1');
    client.close();
  });

  test('sends an idempotent persistent conversation turn', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/conversations/conversation-1/messages');
        expect(request.headers['authorization'], 'Bearer $testToken');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['prompt'], 'Hello RHM');
        expect(body['request_id'], '8e03978e-40d5-43e8-bc93-6894a57f9324');
        expect(body['preferred_provider'], 'gemini');
        return http.Response(
          jsonEncode({
            'conversation_id': 'conversation-1',
            'provider': 'gemini',
            'model': 'gemini-3.6-flash',
            'routing_reason': 'test',
            'replayed': false,
            'user_message': {
              'id': 'user-1',
              'conversation_id': 'conversation-1',
              'role': 'user',
              'content': 'Hello RHM',
              'provider': null,
              'model': null,
              'created_at': '2026-11-07T00:00:00Z',
            },
            'assistant_message': {
              'id': 'assistant-1',
              'conversation_id': 'conversation-1',
              'role': 'assistant',
              'content': 'Hello.',
              'provider': 'gemini',
              'model': 'gemini-3.6-flash',
              'created_at': '2026-11-07T00:00:01Z',
            },
          }),
          200,
        );
      }),
    );

    final turn = await client.sendConversationMessage(
      'conversation-1',
      'Hello RHM',
      requestId: '8e03978e-40d5-43e8-bc93-6894a57f9324',
      preferredProvider: 'gemini',
    );
    expect(turn.assistantMessage.content, 'Hello.');
    expect(turn.userMessage.role, 'user');
    expect(turn.replayed, isFalse);
    client.close();
  });

  test('streams authenticated conversation deltas and final persisted turn', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.method, 'POST');
        expect(
          request.url.path,
          '/conversations/conversation-1/messages/stream',
        );
        expect(request.headers['authorization'], 'Bearer $testToken');
        expect(request.headers['accept'], 'text/event-stream');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['prompt'], 'Hello by voice');
        expect(body['request_id'], '8e03978e-40d5-43e8-bc93-6894a57f9324');
        return http.Response(
          'event: delta\n'
          'data: {"delta":"Hello ","provider":"ollama","model":"local"}\n'
          '\n'
          'event: delta\n'
          'data: {"delta":"there.","provider":"ollama","model":"local"}\n'
          '\n'
          'event: done\n'
          'data: {"conversation_id":"conversation-1","replayed":false,'
          '"user_message":{"id":"user-1","conversation_id":"conversation-1",'
          '"role":"user","content":"Hello by voice","created_at":"2026-11-07T00:00:00Z"},'
          '"assistant_message":{"id":"assistant-1","conversation_id":"conversation-1",'
          '"role":"assistant","content":"Hello there.","provider":"ollama",'
          '"model":"local","created_at":"2026-11-07T00:00:01Z"}}\n'
          '\n',
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      }),
    );
    final deltas = <String>[];

    final turn = await client.sendConversationMessageStream(
      'conversation-1',
      'Hello by voice',
      requestId: '8e03978e-40d5-43e8-bc93-6894a57f9324',
      onDelta: deltas.add,
    );

    expect(deltas, ['Hello ', 'there.']);
    expect(turn.assistantMessage.content, 'Hello there.');
    expect(turn.replayed, isFalse);
    client.close();
  });

  test('supports project, task, memory and safe-agent API contracts', () async {
    final responses = <String, http.Response>{
      '/projects': http.Response(
        jsonEncode([
          {'id': 'project-1', 'name': 'RHM', 'description': null, 'status': 'active'},
        ]),
        200,
      ),
      '/tasks': http.Response(
        jsonEncode([
          {
            'id': 'task-1',
            'title': 'Review app',
            'description': null,
            'status': 'open',
            'priority': 'normal',
            'project_id': null,
          },
        ]),
        200,
      ),
      '/memories': http.Response(
        jsonEncode([
          {
            'id': 'memory-1',
            'content': 'RHM is a personal AI OS',
            'kind': 'semantic',
            'importance': 0.8,
            'confidence': 0.9,
          },
        ]),
        200,
      ),
      '/agent': http.Response(
        jsonEncode({
          'content': 'There is one open task.',
          'provider': 'gemini',
          'model': 'gemini-3.6-flash',
          'tool_calls': 1,
        }),
        200,
      ),
    };
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer $testToken');
        return responses[request.url.path]!;
      }),
    );

    expect((await client.listProjects()).single.name, 'RHM');
    expect((await client.listTasks()).single.status, 'open');
    expect((await client.listMemories()).single.kind, 'semantic');
    expect((await client.runAgent('Review my tasks')).toolCalls, 1);
    client.close();
  });

  test('updates a task status through the validated PATCH route', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/tasks/task-1');
        expect(jsonDecode(request.body), {'status': 'done'});
        return http.Response(
          jsonEncode({
            'id': 'task-1',
            'title': 'Review app',
            'description': null,
            'status': 'done',
            'priority': 'normal',
            'project_id': null,
          }),
          200,
        );
      }),
    );

    final task = await client.updateTask('task-1', status: 'done');
    expect(task.status, 'done');
    client.close();
  });

  test('updates and archives a project through the authenticated PATCH route', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/projects/project-1');
        expect(request.headers['authorization'], 'Bearer $testToken');
        expect(jsonDecode(request.body), {
          'name': 'RHM Mobile',
          'description': null,
          'status': 'archived',
        });
        return http.Response(
          jsonEncode({
            'id': 'project-1',
            'name': 'RHM Mobile',
            'description': null,
            'status': 'archived',
            'created_at': '2026-12-17T10:00:00Z',
            'updated_at': '2026-12-17T11:00:00Z',
          }),
          200,
        );
      }),
    );

    final project = await client.updateProject(
      'project-1',
      name: 'RHM Mobile',
      clearDescription: true,
      status: 'archived',
    );
    expect(project.name, 'RHM Mobile');
    expect(project.status, 'archived');
    expect(project.description, isNull);
    client.close();
  });

  test('clears a task description through explicit null PATCH', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/tasks/task-1');
        expect(jsonDecode(request.body), {'description': null});
        return http.Response(
          jsonEncode({
            'id': 'task-1',
            'title': 'Review app',
            'description': null,
            'status': 'open',
            'priority': 'normal',
            'project_id': null,
          }),
          200,
        );
      }),
    );

    final task = await client.updateTask(
      'task-1',
      clearDescription: true,
    );
    expect(task.description, isNull);
    client.close();
  });

  test('deletes a task only through the explicit confirmed API', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.method, 'DELETE');
        expect(request.url.path, '/tasks/task-1');
        expect(request.headers['authorization'], 'Bearer $testToken');
        expect(jsonDecode(request.body), {'confirm': true});
        return http.Response(
          jsonEncode({'deleted': true, 'id': 'task-1'}),
          200,
        );
      }),
    );

    await client.deleteTask('task-1');
    client.close();
  });

  test('supports project-scoped memory reads and creation', () async {
    var readChecked = false;
    var createChecked = false;
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer $testToken');
        if (request.method == 'GET') {
          expect(request.url.path, '/memories');
          expect(request.url.queryParameters['project_name'], 'RHM');
          readChecked = true;
          return http.Response(
            jsonEncode([
              {
                'id': 'memory-project-1',
                'content': 'Project fact',
                'kind': 'fact',
                'importance': 0.8,
                'confidence': 0.9,
                'project_id': 'project-1',
              },
            ]),
            200,
          );
        }
        expect(request.method, 'POST');
        expect(request.url.path, '/memories');
        expect(jsonDecode(request.body), {
          'content': 'Keep the API stable',
          'kind': 'semantic',
          'importance': 0.5,
          'confidence': 0.7,
          'project_name': 'RHM',
        });
        createChecked = true;
        return http.Response(
          jsonEncode({
            'id': 'memory-project-2',
            'content': 'Keep the API stable',
            'kind': 'semantic',
            'importance': 0.5,
            'confidence': 0.7,
            'project_id': 'project-1',
          }),
          200,
        );
      }),
    );

    final listed = await client.listMemories(projectName: 'RHM');
    final created = await client.createMemory(
      'Keep the API stable',
      projectName: 'RHM',
    );
    expect(readChecked, isTrue);
    expect(createChecked, isTrue);
    expect(listed.single.projectId, 'project-1');
    expect(created.projectId, 'project-1');
    client.close();
  });

  test('loads project context, audit events, and registered devices', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer $testToken');
        if (request.url.pathSegments.contains('context')) {
          expect(request.url.pathSegments, ['projects', 'RHM Mobile', 'context']);
          return http.Response(
            jsonEncode({
              'project': {'name': 'RHM Mobile'},
              'open_tasks': [],
              'memories': [],
            }),
            200,
          );
        }
        if (request.url.path == '/audit') {
          return http.Response(
            jsonEncode([
              {
                'id': 'event-1',
                'event_type': 'conversation',
                'actor': 'user',
                'action': 'conversation.created',
                'entity_type': 'conversation',
                'entity_id': 'conversation-1',
                'created_at': '2026-11-07T00:00:00Z',
              },
            ]),
            200,
          );
        }
        expect(request.url.path, '/devices');
        return http.Response(
          jsonEncode([
            {
              'id': 'device-1',
              'name': 'Huawei',
              'fingerprint': 'aabbcc',
              'status': 'active',
              'last_seen_at': '2026-11-07T00:00:00Z',
              'inventory': {'platform': 'android'},
              'inventory_updated_at': '2026-11-07T00:00:00Z',
            },
          ]),
          200,
        );
      }),
    );

    expect((await client.getProjectContext('RHM Mobile'))['project'], isA<Map>());
    expect((await client.listAuditEvents()).single.action, 'conversation.created');
    final devices = await client.listDevices();
    expect(devices.single.name, 'Huawei');
    expect(devices.single.inventory?['platform'], 'android');
    client.close();
  });

  test('loads filtered and paginated redacted local activity events', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/activity');
        expect(request.headers['authorization'], 'Bearer $testToken');
        expect(request.url.queryParameters, {
          'limit': '20',
          'offset': '40',
          'event_type': 'task',
          'entity_type': 'task',
        });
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

    final events = await client.listActivityEvents(
      limit: 20,
      offset: 40,
      eventType: 'task',
      entityType: 'task',
    );
    expect(events, hasLength(1));
    expect(events.single.action, 'task.updated');
    expect(events.single.payload['changed_fields'], ['priority', 'status']);
    client.close();
  });

  test('deletes conversations and revokes devices only through explicit calls', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer $testToken');
        if (request.url.path == '/conversations/conversation-1') {
          expect(request.method, 'DELETE');
          expect(jsonDecode(request.body), {'confirm': true});
          return http.Response('{"deleted":true,"id":"conversation-1"}', 200);
        }
        expect(request.method, 'POST');
        expect(request.url.path, '/devices/device-1/revoke');
        expect(jsonDecode(request.body), {'confirm': true});
        return http.Response('{"id":"device-1","status":"revoked"}', 200);
      }),
    );

    await client.deleteConversation('conversation-1');
    await client.revokeDevice('device-1');
    client.close();
  });

  test('lists and uploads a local file with encoded name and bounded bytes', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer $testToken');
        if (request.method == 'GET') {
          expect(request.url.path, '/files');
          expect(request.url.queryParameters, {
            'limit': '50',
            'offset': '0',
            'project_id': 'project-1',
          });
          return http.Response.bytes(
            utf8.encode(
              jsonEncode([
                {
                  'file_id': 'file-1',
                  'project_id': 'project-1',
                  'name': 'بحث عربي.pdf',
                  'media_type': 'application/pdf',
                  'size_bytes': 12,
                  'sha256': 'a' * 64,
                },
              ]),
            ),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        expect(request.method, 'POST');
        expect(request.url.path, '/files');
        expect(request.headers['x-rhm-file-name'], Uri.encodeComponent('بحث عربي.pdf'));
        expect(request.headers['content-type'], 'text/plain');
        expect(request.headers['x-rhm-project-id'], 'project-1');
        expect(request.bodyBytes, [104, 101, 108, 108, 111]);
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'file_id': 'file-2',
              'name': 'بحث عربي.txt',
              'media_type': 'text/plain',
              'size_bytes': 5,
              'sha256': 'b' * 64,
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final files = await client.listLocalFiles(projectId: 'project-1');
    expect(files, hasLength(1));
    expect(files.single['name'], 'بحث عربي.pdf');

    final uploaded = await client.uploadLocalFile(
      name: 'بحث عربي.pdf',
      mediaType: 'text/plain',
      bytes: [104, 101, 108, 108, 111],
      projectId: 'project-1',
    );
    expect(uploaded['file_id'], 'file-2');
    client.close();
  });

  test('downloads and deletes local files only with explicit confirmation', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer $testToken');
        if (request.method == 'GET') {
          expect(request.url.path, '/files/file-1/content');
          return http.Response.bytes([1, 2, 3], 200);
        }
        expect(request.method, 'DELETE');
        expect(request.url.path, '/files/file-1');
        expect(jsonDecode(request.body), {'confirm': true});
        return http.Response('{"deleted":true}', 200);
      }),
    );

    expect(await client.downloadLocalFile('file-1'), [1, 2, 3]);
    await client.deleteLocalFile('file-1', confirm: true);
    client.close();
  });

  test('creates a multi-agent task plan through the validated API', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/agent-plans');
        expect(request.headers['authorization'], 'Bearer $testToken');
        expect(jsonDecode(request.body), {
          'project_id': 'project-1',
          'title': 'Research and review',
          'tasks': [
            {
              'task_id': 'research',
              'agent_id': 'agent-1',
              'description': 'Collect local project notes.',
              'depends_on': [],
            },
            {
              'task_id': 'review',
              'agent_id': 'agent-2',
              'description': 'Review the collected notes.',
              'depends_on': ['research'],
            },
          ],
        });
        return http.Response(
          jsonEncode({
            'plan_id': 'plan-1',
            'title': 'Research and review',
            'status': 'planned',
            'execution_enabled': false,
            'topological_order': ['research', 'review'],
          }),
          200,
        );
      }),
    );

    final plan = await client.createAgentPlan(
      projectId: 'project-1',
      title: 'Research and review',
      tasks: [
        {
          'task_id': 'research',
          'agent_id': 'agent-1',
          'description': 'Collect local project notes.',
          'depends_on': [],
        },
        {
          'task_id': 'review',
          'agent_id': 'agent-2',
          'description': 'Review the collected notes.',
          'depends_on': ['research'],
        },
      ],
    );
    expect(plan['plan_id'], 'plan-1');
    expect(plan['execution_enabled'], isFalse);
    client.close();
  });

  test('edits a saved memory through the validated PATCH route', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/memories/memory-1');
        expect(jsonDecode(request.body), {'content': 'Updated fact'});
        return http.Response(
          jsonEncode({
            'id': 'memory-1',
            'content': 'Updated fact',
            'kind': 'semantic',
            'importance': 0.5,
            'confidence': 0.7,
          }),
          200,
        );
      }),
    );

    expect((await client.updateMemory('memory-1', content: 'Updated fact')).content, 'Updated fact');
    client.close();
  });



  test('deletes a memory with explicit confirmation and JSON content type', () async {
    final client = RhmApiClient(
      serverUrl: 'http://127.0.0.1:8000',
      token: testToken,
      httpClient: MockClient((request) async {
        expect(request.method, 'DELETE');
        expect(request.url.path, '/memories/memory-1');
        expect(request.url.queryParameters['confirm'], 'true');
        expect(request.headers['content-type'], 'application/json');
        expect(jsonDecode(request.body), {'confirm': true});
        return http.Response('{"deleted":true,"id":"memory-1"}', 200);
      }),
    );

    await client.deleteMemory('memory-1');
    client.close();
  });


}
