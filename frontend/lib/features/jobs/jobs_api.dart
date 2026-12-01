import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../seeker/seeker_api.dart';
import '../auth/session.dart';

final jobsApiProvider = Provider<JobsApi>(
  (ref) => JobsApi(ref.watch(seekerApiProvider)),
);

class JobsApi {
  JobsApi(this.api);
  final SeekerApi api;

  Future<List<dynamic>> all(String path, {String? company}) async {
    final result = <dynamic>[];
    for (var offset = 0; offset <= 10000; offset += 100) {
      final uri = Uri.parse(path);
      final page = await call(
        uri
            .replace(
              queryParameters: {
                ...uri.queryParameters,
                'limit': '100',
                'offset': '$offset',
              },
            )
            .toString(),
        company: company,
      ) as List;
      result.addAll(page);
      if (page.length < 100) break;
    }
    return result;
  }

  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    String? company,
  }) {
    final uri = Uri.parse(path);
    final scoped = uri.replace(
      queryParameters: {...uri.queryParameters, 'company_id': ?company},
    );
    return api.requestAt(
      scoped.toString(),
      method: method,
      body: body,
      absolute: true,
      authenticated: !path.startsWith('/jobs'),
    );
  }
}

final companySelectionProvider = NotifierProvider<CompanySelection, String?>(
  CompanySelection.new,
);

class CompanySelection extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(sessionProvider);
    return null;
  }

  void select(String? id) => state = id;
}
