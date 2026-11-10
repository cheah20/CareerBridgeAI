import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../app/config.dart';
import '../auth/auth_backend.dart';
import '../auth/session.dart';

/// Testing mode API (backend `/testing/...`, only on this computer, no login).

class RoleOption {
  const RoleOption(this.id, this.title);
  final String id;
  final String title;
}

class FieldOption {
  const FieldOption(this.name, this.roles);
  final String name;
  final List<RoleOption> roles;
}

class Catalog {
  const Catalog(this.fields, this.levels);
  final List<FieldOption> fields;

  /// level id -> label, in order (entry ... lead).
  final Map<String, String> levels;
}

class TestingFailure implements Exception {
  const TestingFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

abstract class TestingApi {
  Future<Map<String, dynamic>> writingDraft(
    String id,
    String title,
    String notes,
  );
  Future<Map<String, dynamic>> digest();
  Future<Map<String, dynamic>> markDigestRead();
  Future<Catalog> catalog();

  Future<Map<String, dynamic>> restoreCoach(String entryId);

  Future<Map<String, dynamic>> startCoach(String entryId, String goal);

  Future<Map<String, dynamic>> replyCoach(String id, String text);

  Future<Map<String, dynamic>> reviseCoach(String id, String text);

  Future<Map<String, dynamic>> confirmCoach(String id);
  Future<Map<String, dynamic>> practicePack(String id);
  Future<Map<String, dynamic>> practiseSkill(String id, String skill);

  /// Start an analysis in the background; returns the task (id, status, step).
  Future<Map<String, dynamic>> startAnalysis({
    required Uint8List bytes,
    required String fileName,
    required String roleId,
    required String level,
    required bool useLlm,
  });

  /// Task status: pending, processing, completed (with `entry`) or failed (with `error`).
  Future<Map<String, dynamic>> task(String id);

  /// Save corrected resume details; returns the entry scored again.
  Future<Map<String, dynamic>> saveProfile(
    String id,
    Map<String, dynamic> profile,
  );

  /// AI requests left today for this tester.
  Future<Map<String, dynamic>> usage();

  Future<List<Map<String, dynamic>>> logbook();

  Future<Map<String, dynamic>> entry(String id);

  /// Ask the AI coach for tips on a saved analysis; returns {advice, advice_error}.
  Future<Map<String, dynamic>> advice(String id);

  /// Preview the score at another level or with extra skills (nothing is saved).
  Future<Map<String, dynamic>> whatIf(
    String id, {
    required String level,
    List<String> skills = const [],
  });

  /// A thumbs up or down on part of the result, kept in the logbook.
  Future<void> feedback(
    String id, {
    required String section,
    required bool helpful,
  });
}

final testingApiProvider = Provider<TestingApi>((ref) {
  final session = ref.watch(sessionProvider);
  // a real login saves to the person's own account; otherwise local testing mode
  if (session.isLoggedIn && !session.isPreview) {
    final auth = ref.watch(authBackendProvider);
    return HttpTestingApi(
      AppConfig.apiBaseUrl,
      prefix: '/seeker',
      client: _SignedInClient(() => auth.currentAccessToken),
    );
  }
  return HttpTestingApi(AppConfig.apiBaseUrl);
});

class _SignedInClient extends http.BaseClient {
  _SignedInClient(this._token);

  final String? Function() _token;
  final _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final token = _token();
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    return _inner.send(request);
  }
}

final catalogProvider = FutureProvider<Catalog>(
  (ref) => ref.read(testingApiProvider).catalog(),
  retry: (_, _) => null,
);

final usageProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
  (ref) => ref.read(testingApiProvider).usage(),
  retry: (_, _) => null,
);

final logbookProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>(
  (ref) => ref.read(testingApiProvider).logbook(),
  retry: (_, _) => null,
);

class HttpTestingApi implements TestingApi {
  @override
  Future<Map<String, dynamic>> writingDraft(
    String id,
    String title,
    String notes,
  ) => _coachPost('/entries/$id/draft', {
    'job_title': title,
    'job_notes': notes,
  });

  Future<Map<String, dynamic>> checkJobDraft(Map<String, dynamic> draft) =>
      _coachPost('/jobs/check', draft);

  // the away digest is local testing only for now
  @override
  Future<Map<String, dynamic>> digest() async => _local
      ? await _send(() => _client.get(_uri('/agents/digest?viewer=seeker')))
            as Map<String, dynamic>
      : {'items': []};

  @override
  Future<Map<String, dynamic>> markDigestRead() async =>
      _local ? await _coachPost('/digest/read?viewer=seeker', {}) : {};

  HttpTestingApi(
    this._baseUrl, {
    http.Client? client,
    String prefix = '/testing',
  }) : _client = client ?? http.Client(),
       _prefix = prefix;

  final String _baseUrl;
  final http.Client _client;
  final String _prefix;

  bool get _local => _prefix == '/testing';

  Uri _uri(String path) => Uri.parse('$_baseUrl$_prefix$path');

  Future<dynamic> _send(
    Future<http.Response> Function() request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } catch (_) {
      throw TestingFailure(
        _local
            ? 'Cannot reach the CareerBridge server. Is the backend running with TESTING_MODE=true?'
            : 'Cannot reach the CareerBridge server. Please try again in a moment.',
      );
    }
    final dynamic body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      throw const TestingFailure(
        'The server could not do this. Please try again.',
      );
    }
    if (response.statusCode == 200) return body;
    if (response.statusCode == 404 &&
        response.request?.url.path.endsWith('/catalog') == true) {
      throw const TestingFailure(
        'Testing mode is off on the server. Set TESTING_MODE=true in ai_backend/.env.',
      );
    }
    throw TestingFailure(_message(body) ?? 'The server could not do this.');
  }

  static String? _message(dynamic body) {
    if (body is! Map) return null;
    if (body['detail'] is String) return body['detail'] as String;
    final error = body['error'];
    return error is Map ? error['message'] as String? : null;
  }

  Future<Map<String, dynamic>> _coachPost(
    String path,
    Map<String, dynamic> body,
  ) async => await _send(
    () => _client.post(
      _uri('/agents$path'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ),
    timeout: const Duration(seconds: 120),
  ) as Map<String, dynamic>;

  @override
  Future<Map<String, dynamic>> restoreCoach(String entryId) async => _local
      ? {'run': null, 'mission': null}
      : await _send(
          () => _client.get(
            _uri('/agents/entries/${Uri.encodeComponent(entryId)}/coach'),
          ),
        ) as Map<String, dynamic>;

  @override
  Future<Map<String, dynamic>> startCoach(String entryId, String goal) =>
      _coachPost('/coach', {'entry_id': entryId, 'goal': goal});

  @override
  Future<Map<String, dynamic>> replyCoach(String id, String text) =>
      _coachPost('/runs/$id/reply', {'text': text});

  @override
  Future<Map<String, dynamic>> reviseCoach(String id, String text) =>
      _coachPost('/runs/$id/revise', {'text': text});

  @override
  Future<Map<String, dynamic>> confirmCoach(String id) =>
      _coachPost('/runs/$id/confirm', {});

  @override
  Future<Map<String, dynamic>> practicePack(String id) async =>
      await _send(() => _client.get(_uri('/agents/missions/$id/practice')))
          as Map<String, dynamic>;

  @override
  Future<Map<String, dynamic>> practiseSkill(String id, String skill) =>
      _coachPost(
        '/missions/$id/practice/${Uri.encodeComponent(skill)}/done',
        {},
      );

  @override
  Future<Catalog> catalog() async {
    final body = await _send(
      () => _client.get(_uri('/catalog')),
    ) as Map<String, dynamic>;
    final fields = [
      for (final f in body['fields'] as List)
        FieldOption(f['field'] as String, [
          for (final r in f['roles'] as List)
            RoleOption(r['id'] as String, r['title'] as String),
        ]),
    ];
    final levels = {
      for (final l in body['levels'] as List)
        l['id'] as String: l['label'] as String,
    };
    return Catalog(fields, levels);
  }

  @override
  Future<Map<String, dynamic>> startAnalysis({
    required Uint8List bytes,
    required String fileName,
    required String roleId,
    required String level,
    required bool useLlm,
  }) async {
    final request = http.MultipartRequest('POST', _uri('/tasks'))
      ..fields.addAll({'role_id': roleId, 'level': level, 'use_llm': '$useLlm'})
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: fileName),
      );
    final body = await _send(
      () async => http.Response.fromStream(await _client.send(request)),
      timeout: const Duration(seconds: 60),
    );
    return body as Map<String, dynamic>;
  }

  @override
  Future<Map<String, dynamic>> task(String id) async =>
      await _send(() => _client.get(_uri('/tasks/$id')))
          as Map<String, dynamic>;

  @override
  Future<Map<String, dynamic>> saveProfile(
    String id,
    Map<String, dynamic> profile,
  ) async => await _send(
    () => _client.put(
      _uri('/logbook/$id/profile'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'profile': profile}),
    ),
  ) as Map<String, dynamic>;

  @override
  Future<Map<String, dynamic>> usage() async =>
      await _send(() => _client.get(_uri('/usage'))) as Map<String, dynamic>;

  @override
  Future<List<Map<String, dynamic>>> logbook() async {
    final body = await _send(() => _client.get(_uri('/logbook'))) as List;
    return body.cast<Map<String, dynamic>>();
  }

  @override
  Future<Map<String, dynamic>> advice(String id) async => await _send(
    () => _client.post(_uri('/logbook/$id/advice')),
    timeout: const Duration(seconds: 120),
  ) as Map<String, dynamic>;

  @override
  Future<Map<String, dynamic>> whatIf(
    String id, {
    required String level,
    List<String> skills = const [],
  }) async => await _send(
    () => _client.post(
      _uri('/logbook/$id/whatif'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'level': level, 'skills': skills}),
    ),
  ) as Map<String, dynamic>;

  @override
  Future<void> feedback(
    String id, {
    required String section,
    required bool helpful,
  }) async {
    await _send(
      () => _client.post(
        _uri('/logbook/$id/feedback'),
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({'section': section, 'helpful': helpful}),
      ),
    );
  }

  @override
  Future<Map<String, dynamic>> entry(String id) async =>
      await _send(() => _client.get(_uri('/logbook/$id')))
          as Map<String, dynamic>;
}
