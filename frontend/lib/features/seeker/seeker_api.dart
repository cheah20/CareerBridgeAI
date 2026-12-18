import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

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
        _apiError(response) ??
            (response.statusCode == 403
                ? 'You do not have access to this page.'
                : response.statusCode == 409
                ? 'This record changed. Refresh and review the latest version.'
                : response.statusCode == 503
                ? 'The service is unavailable. Please try again.'
                : 'This action could not be completed. Refresh and try again.'),
      );
    }
    return response;
  }

  Future<void> uploadProof(
    String company,
    Uint8List bytes,
    String extension,
  ) async {
    final access = token();
    if (access == null) throw Exception('Sign in to upload proof.');
    final mime = {
      'pdf': 'application/pdf',
      'png': 'image/png',
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
    }[extension];
    if (mime == null || bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
      throw Exception('Choose a PDF, PNG or JPEG file up to 5 MB.');
    }
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${AppConfig.apiBaseUrl}/recruiter/company/proof')
          .replace(queryParameters: {'company_id': company}),
    );
    request.headers['Authorization'] = 'Bearer $access';
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: 'proof.$extension',
        contentType: MediaType.parse(mime),
      ),
    );
    final response = await client
        .send(request)
        .timeout(const Duration(seconds: 30));
    await response.stream.drain<void>();
    if (response.statusCode != 200) {
      throw Exception('Proof could not be uploaded. Please try again.');
    }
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

String? _apiError(http.Response response) {
  try {
    final body = jsonDecode(response.body);
    final error = body is Map ? body['error'] : null;
    final message = error is Map ? error['message'] : null;
    return message is String && message.isNotEmpty ? message : null;
  } catch (_) {
    return null;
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

class SkillCatalogue {
  SkillCatalogue(this.names, this.aliases)
    : _byLower = {for (final name in names) name.toLowerCase(): name};

  factory SkillCatalogue.fromJson(Map<String, dynamic> data) => SkillCatalogue(
    [
      for (final name in data['names'] as List? ?? const [])
        if (name is String) name,
    ],
    {
      for (final entry in (data['aliases'] as Map? ?? const {}).entries)
        if (entry.key is String && entry.value is String)
          '${entry.key}'.toLowerCase(): '${entry.value}',
    },
  );

  final List<String> names;
  final Map<String, String> aliases;
  final Map<String, String> _byLower;

  String? canonical(String name) {
    final key = name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    if (key.isEmpty) return null;
    final hit = _byLower[key] ?? aliases[key];
    return hit == null ? null : (_byLower[hit.toLowerCase()] ?? hit);
  }

  bool knows(String name) => canonical(name) != null;

  List<String> suggest(String query, {int limit = 8}) {
    final q = query.trim().toLowerCase();
    if (q.length < 2) return const [];
    final starts = <String>[];
    final contains = <String>[];
    for (final name in names) {
      final lower = name.toLowerCase();
      if (lower.startsWith(q)) {
        starts.add(name);
      } else if (lower.contains(q)) {
        contains.add(name);
      }
    }
    final aliasHits = <String>[];
    for (final entry in aliases.entries) {
      if (!entry.key.contains(q)) continue;
      final target = _byLower[entry.value.toLowerCase()] ?? entry.value;
      if (!starts.contains(target) &&
          !contains.contains(target) &&
          !aliasHits.contains(target)) {
        aliasHits.add(target);
      }
    }
    final out = [
      ...starts,
      ...aliasHits.where((name) => !starts.contains(name)),
      ...contains.where(
        (name) => !starts.contains(name) && !aliasHits.contains(name),
      ),
    ];
    return out.take(limit).toList();
  }
}

final skillCatalogueProvider = FutureProvider.autoDispose<SkillCatalogue>((
  ref,
) async {
  final data = await ref.watch(seekerApiProvider).request('/skills');
  return SkillCatalogue.fromJson(Map<String, dynamic>.from(data as Map));
}, retry: (_, _) => null);

final suggestedSkillsProvider = FutureProvider.autoDispose<List<String>>((
  ref,
) async {
  final api = ref.watch(seekerApiProvider);
  final rows = await api.request('/logbook') as List;
  final latest = rows.whereType<Map>().firstOrNull;
  if (latest == null) return [];
  List<String> read(List? skills) => [
    for (final skill in skills ?? const [])
      if (skill is String && skill.trim().isNotEmpty) skill.trim(),
  ];
  final profile = latest['profile'];
  final inline =
      latest['skills'] ?? (profile is Map ? profile['skills'] : null);
  if (inline is List) return read(inline);
  final id = latest['id'];
  if (id is! String) return [];
  final entry = await api.request('/logbook/${Uri.encodeComponent(id)}');
  final detail = entry is Map ? entry['profile'] : null;
  final skills = detail is Map ? detail['skills'] : null;
  return read(skills is List ? skills : null);
}, retry: (_, _) => null);

final latestAnalysesProvider = FutureProvider.autoDispose<List<dynamic>>(
  (ref) async =>
      await ref.watch(seekerApiProvider).request('/logbook') as List<dynamic>,
  retry: (_, _) => null,
);
final homeRecommendationsProvider = FutureProvider.autoDispose<List<dynamic>>(
  (ref) async =>
      await ref.watch(seekerApiProvider).request('/jobs/recommended?limit=3')
          as List<dynamic>,
  retry: (_, _) => null,
);
final applicationCountProvider = FutureProvider.autoDispose<int>((ref) async {
  final api = ref.watch(seekerApiProvider);
  var count = 0;
  for (var offset = 0; offset <= 10000; offset += 100) {
    final rows =
        await api.request('/applications?limit=100&offset=$offset') as List;
    count += rows.length;
    if (rows.length < 100) return count;
  }
  throw Exception(
    'Your application count is unavailable. Please open My applications.',
  );
}, retry: (_, _) => null);
final helperDraftsProvider = FutureProvider.autoDispose<List<dynamic>>(
  (ref) async =>
      await ref.watch(seekerApiProvider).request('/drafts') as List<dynamic>,
  retry: (_, _) => null,
);
