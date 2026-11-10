import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../app/config.dart';
import '../auth/auth_backend.dart';
import '../auth/session.dart';

final seekerApiProvider = Provider<SeekerApi>((ref) {
  final session = ref.watch(sessionProvider);
  final auth = ref.watch(authBackendProvider);
  final client = http.Client();
  ref.onDispose(client.close);
  return SeekerApi(
    client,
    () => session.isPreview ? null : auth.currentAccessToken,
  );
});

class SeekerApi {
  SeekerApi(this.client, this.token);
  final http.Client client;
  final String? Function() token;

  Future<http.Response> send(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    bool absolute = false,
    bool authenticated = true,
  }) async {
    final access = authenticated ? token() : null;
    if (authenticated && access == null) {
      throw Exception('Sign in to view your saved career data.');
    }
    final request = http.Request(
      method,
      Uri.parse('${AppConfig.apiBaseUrl}${absolute ? '' : '/seeker'}$path'),
    );
    request.headers['Content-Type'] = 'application/json';
    if (access != null) request.headers['Authorization'] = 'Bearer $access';
    if (body != null) request.body = jsonEncode(body);
    final http.Response response;
    try {
      response = await http.Response.fromStream(await client.send(request))
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw Exception('Cannot reach the server. Please try again.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        response.statusCode == 403
            ? 'You do not have access to this page.'
            : response.statusCode == 409
            ? 'This record changed. Refresh and review the latest version.'
            : response.statusCode == 503
            ? 'The service is unavailable. Please try again.'
            : 'This action could not be completed. Refresh and try again.',
      );
    }
    return response;
  }

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) => requestAt(path, method: method, body: body);

  Future<dynamic> requestAt(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    bool absolute = false,
    bool authenticated = true,
  }) async {
    final response = await send(
      path,
      method: method,
      body: body,
      absolute: absolute,
      authenticated: authenticated,
    );
    try {
      return jsonDecode(response.body);
    } catch (_) {
      throw Exception(
        'The server returned an unreadable response. Please try again.',
      );
    }
  }
}

final resumesProvider = FutureProvider.autoDispose<List<dynamic>>(
  (ref) async =>
      await ref.watch(seekerApiProvider).request('/resumes') as List<dynamic>,
  retry: (_, _) => null,
);
final missionsProvider = FutureProvider.autoDispose<List<dynamic>>(
  (ref) async =>
      await ref.watch(seekerApiProvider).request('/missions') as List<dynamic>,
  retry: (_, _) => null,
);
final profileProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
  (ref) async =>
      await ref.watch(seekerApiProvider).request('/profile')
          as Map<String, dynamic>,
  retry: (_, _) => null,
);
