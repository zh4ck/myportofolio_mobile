import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myportofolio_mobile/models/education.dart';
import 'package:myportofolio_mobile/services/api_client.dart';
import 'package:myportofolio_mobile/services/auth_state.dart';

void main() {
  test('project API maps JSON, omits server ID and sends token', () async {
    final client = ApiClient(
      baseUrl: 'http://example.test',
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {
                'id': 'uuid',
                'title': 'Portfolio',
                'description': 'Web',
                'tech_stack': 'web-development',
                'project_url': 'https://example.com',
                'project_image_url': null,
              },
            ]),
            200,
          );
        }
        expect(request.headers['authorization'], 'Token key');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['tech_stack'], 'web-development');
        expect(body.containsKey('id'), isFalse);
        return http.Response(jsonEncode({...body, 'id': 'new-uuid'}), 201);
      }),
    );
    addTearDown(client.dispose);
    final projects = await client.getProjects();
    expect(projects.single.id, 'uuid');
    expect(projects.single.projectImageUrl, '');
    final created = await client.createProject(projects.single, token: 'key');
    expect(created.id, 'new-uuid');
  });

  test('education API maps dates and authenticated payload', () async {
    final client = ApiClient(
      baseUrl: 'http://example.test',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/education/');
        expect(request.headers['accept'], 'application/json');
        if (request.method == 'GET') {
          expect(request.headers.containsKey('authorization'), isFalse);
          return http.Response.bytes(
            utf8.encode(
              '[{"id":"one","institution":"Université","major":"Informatique","started_at":"2023-08-15"}]',
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        expect(request.method, 'POST');
        expect(request.headers['authorization'], 'Token key');
        expect(request.headers['content-type'], startsWith('application/json'));
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body, {
          'institution': 'Université',
          'major': 'Informatique',
          'started_at': '2023-08-15',
        });
        return http.Response.bytes(
          utf8.encode(jsonEncode({...body, 'id': 'two'})),
          201,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    final education = (await client.getEducations()).single;
    expect(education.startedAt, '2023-08-15');
    expect(education.institution, 'Université');
    final created = await client.createEducation(education, token: 'key');
    expect(created.id, 'two');
    expect(created.institution, 'Université');
  });

  test('education public GET handles empty lists and HTTP failures', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'http://example.test',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/education/');
        expect(request.headers.containsKey('authorization'), isFalse);
        calls++;
        return calls == 1
            ? http.Response('[]', 200)
            : http.Response('unavailable', 503);
      }),
    );
    addTearDown(client.dispose);
    expect(await client.getEducations(), isEmpty);
    await expectLater(
      client.getEducations(),
      throwsA(
        isA<ApiException>()
            .having((error) => error.statusCode, 'statusCode', 503)
            .having((error) => error.message, 'message', 'unavailable'),
      ),
    );
  });

  test(
    'education API preserves HTTP errors and UTF-8 validation details',
    () async {
      for (final status in [400, 401, 403]) {
        const body = '{"institution":["Établissement invalide."]}';
        final client = ApiClient(
          baseUrl: 'http://example.test',
          client: MockClient((request) async {
            expect(request.method, 'POST');
            expect(request.url.path, '/api/v1/education/');
            return http.Response.bytes(
              utf8.encode(body),
              status,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
        addTearDown(client.dispose);
        await expectLater(
          client.createEducation(
            const Education(
              institution: '',
              major: 'CS',
              startedAt: '2023-08-15',
            ),
            token: 'key',
          ),
          throwsA(
            isA<ApiException>()
                .having((error) => error.statusCode, 'statusCode', status)
                .having((error) => error.message, 'message', body),
          ),
        );
      }
    },
  );

  test('login stores token and failed logout still clears state', () async {
    final client = ApiClient(
      baseUrl: 'http://example.test',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/token/')) {
          expect(jsonDecode(request.body), {
            'username': 'admin',
            'password': 'secret',
          });
          return http.Response('{"token":"key"}', 200);
        }
        expect(request.headers['authorization'], 'Token key');
        return http.Response('unavailable', 500);
      }),
    );
    addTearDown(client.dispose);
    final auth = AuthState(client);
    addTearDown(auth.dispose);
    await auth.login('admin', 'secret');
    expect(auth.isLoggedIn, isTrue);
    await expectLater(auth.logout(), throwsA(isA<ApiException>()));
    expect(auth.isLoggedIn, isFalse);
  });
}
