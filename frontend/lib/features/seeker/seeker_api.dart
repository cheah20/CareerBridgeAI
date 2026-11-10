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

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    final access = token();
    if (access == null) {
      throw Exception('Sign in to view your saved career data.');
    }
    final request = http.Request(
      method,
      Uri.parse('${AppConfig.apiBaseUrl}/seeker$path'),
    );
    request.headers.addAll({
      'Authorization': 'Bearer $access',
      'Content-Type': 'application/json',
    });
    if (body != null) request.body = jsonEncode(body);
    final http.Response response;
    try {
      response = await http.Response.fromStream(await client.send(request))
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw Exception('Cannot reach the server. Please try again.');
    }
    final data = jsonDecode(response.body);
    if (response.statusCode != 200) {
      throw Exception(
        data is Map && data['detail'] is String
            ? data['detail']
            : 'Please refresh and try again.',
      );
    }
    return data;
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
