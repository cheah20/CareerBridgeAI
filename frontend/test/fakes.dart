import 'dart:async';
import 'dart:typed_data';

import 'package:careerbridge_ai/features/auth/auth_backend.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:careerbridge_ai/features/shell/server_status.dart';
import 'package:careerbridge_ai/features/testing/testing_api.dart';

// In-memory stand-in for the Supabase Auth backend in tests.
class FakeAuthBackend implements AuthBackend {
  FakeAuthBackend({
    Map<String, String>? accounts,
    this.needsConfirmation = true,
    String? savedToken,
  }) : accounts = accounts ?? {},
       _token = savedToken;

  // Maps each confirmed account email to its stored password.
  final Map<String, String> accounts;
  final bool needsConfirmation;
  final signUps = <Map<String, String>>[];
  final resets = <String>[];
  final codes = <String>[];
  int googleSignIns = 0;
  bool google = false;
  String? newPassword;
  bool recovering = false;

  final _changes = StreamController<String?>.broadcast();
  String? _token;

  @override
  String? get currentAccessToken => _token;

  @override
  Stream<String?> get tokenChanges => _changes.stream;

  @override
  Future<void> sendPasswordReset(String email) async => resets.add(email);

  @override
  Future<void> updatePassword(String password) async {
    if (!recovering) {
      throw const AuthFailure(
        'This reset link has expired. Ask for a new one.',
      );
    }
    newPassword = password;
  }

  @override
  Future<void> resetWithCode(String email, String code, String password) async {
    if (code != '123456') {
      throw const AuthFailure('This code is wrong or has expired.');
    }
    recovering = true;
    await updatePassword(password);
  }

  @override
  Future<void> verifySignupCode(String email, String code) async {
    if (code != '123456') {
      throw const AuthFailure('This code is wrong or has expired.');
    }
    codes.add(email);
    _token = 'token:$email';
    _changes.add(_token);
  }

  @override
  Future<void> resendSignupCode(String email) async =>
      resets.add('code:$email');

  @override
  Future<void> signInWithGoogle() async => googleSignIns++;

  @override
  bool get googleLinked => google;

  @override
  Future<void> linkGoogle() async => google = true;

  @override
  Future<void> signIn({required String email, required String password}) async {
    if (accounts[email] != password) {
      throw const AuthFailure('Email or password is incorrect.');
    }
    _token = 'token:$email';
    _changes.add(_token);
  }

  @override
  Future<bool> signUp({
    required String email,
    required String password,
    required String fullName,
    required String role,
  }) async {
    signUps.add({'email': email, 'fullName': fullName, 'role': role});
    return needsConfirmation;
  }

  @override
  Future<void> signOut() async {
    _token = null;
    _changes.add(null);
  }
}

// Stand-in for GET /me, mapping token:<email> to a role.
class FakeProfileApi implements ProfileApi {
  FakeProfileApi(
    this.rolesByEmail, {
    this.failWith,
    this.superAdmins = const {},
    this.adminStates = const {},
    this.fullNames = const {},
  });

  final Map<String, String> rolesByEmail;
  final String? failWith;
  final Set<String> superAdmins;
  final Map<String, String> adminStates;
  final Map<String, String> fullNames;
  final onboarding = <Map<String, String>>[];

  @override
  Future<Me> fetchMe(String accessToken) async {
    if (failWith != null) throw AuthFailure(failWith!);
    final email = accessToken.replaceFirst('token:', '');
    final role = rolesByEmail[email];
    if (role == null) throw const AuthFailure('User profile not found.');
    return Me(
      id: 'id-$email',
      email: email,
      role: role,
      isSuperAdmin: superAdmins.contains(email) || role == 'super_admin',
      adminState: adminStates[email] ?? 'active',
      fullName: fullNames[email],
    );
  }

  @override
  Future<void> completeAdminOnboarding(
    String accessToken, {
    required String fullName,
    required String notificationEmail,
    required String newPassword,
  }) async {
    onboarding.add({
      'token': accessToken,
      'full_name': fullName,
      'notification_email': notificationEmail,
      'new_password': newPassword,
    });
  }
}

// Stand-in for the role home endpoints at GET /<role>/home.
class FakeHomeApi implements HomeApi {
  FakeHomeApi({this.failWith});

  final String? failWith;
  final calls = <UserRole>[];

  @override
  Future<HomeInfo> fetchHome(String accessToken, UserRole role) async {
    calls.add(role);
    if (failWith != null) throw AuthFailure(failWith!);
    return HomeInfo(role: role.apiValue, area: role.label);
  }
}

// In-memory stand-in for the testing-mode API used by tests.
class FakeTestingApi implements TestingApi {
  Map<String, dynamic> writingResult = {
    'draft': 'A draft to edit',
    'skills_used': ['Python'],
    'missing_skills': ['SQL'],
    'receipt': {
      'model_used': true,
      'trigger': 'you asked for a draft',
      'finished_at': '2026-11-09T12:00:00Z',
      'next_decision': 'You edit and decide whether to use it',
    },
  };
  bool writingError = false;
  final writingCalls = <List<String>>[];

  @override
  Future<Map<String, dynamic>> writingDraft(
    String id,
    String title,
    String notes,
  ) async {
    writingCalls.add([id, title, notes]);
    if (writingError) throw const TestingFailure('Unavailable');
    return writingResult;
  }

  Map<String, dynamic> digestData = {'items': []};
  int digestReads = 0;

  @override
  Future<Map<String, dynamic>> digest() async => digestData;

  @override
  Future<Map<String, dynamic>> markDigestRead() async {
    digestReads++;
    digestData = {'items': []};
    return {'read_at': '2026-11-08T12:00:00Z'};
  }

  FakeTestingApi({List<Map<String, dynamic>>? entries})
    : entries = entries ?? [sampleEntry()];

  final List<Map<String, dynamic>> entries;
  Map<String, dynamic> coachRun = sampleCoachRun();
  Map<String, dynamic> restoredCoach = {'run': null, 'mission': null};
  String? restoreError;
  final restoredEntries = <String>[];

  @override
  Future<Map<String, dynamic>> restoreCoach(String entryId) async {
    restoredEntries.add(entryId);
    if (restoreError != null) throw TestingFailure(restoreError!);
    return restoredCoach;
  }

  String? coachError;
  final coachCalls = <Map<String, String>>[];

  Future<Map<String, dynamic>> _coach(
    String action,
    String id,
    String text,
  ) async {
    coachCalls.add({'action': action, 'id': id, 'text': text});
    if (coachError != null) throw TestingFailure(coachError!);
    return coachRun;
  }

  @override
  Future<Map<String, dynamic>> startCoach(String entryId, String goal) =>
      _coach('start', entryId, goal);

  @override
  Future<Map<String, dynamic>> replyCoach(String id, String text) =>
      _coach('reply', id, text);

  @override
  Future<Map<String, dynamic>> reviseCoach(String id, String text) =>
      _coach('revise', id, text);

  @override
  Future<Map<String, dynamic>> confirmCoach(String id) async {
    await _coach('confirm', id, '');
    return {
      'run': {
        ...coachRun,
        'waiting_for': null,
        'draft': null,
        'reply': 'You can follow your plan now.',
      },
      'mission': {'id': 'coach-1', 'deadline': '2027-02-06'},
    };
  }

  Map<String, dynamic> pack = {'state': 'ready', 'skills': [], 'receipt': null};
  int practiceCalls = 0;
  bool practiceFails = false;
  final practised = <String>[];

  @override
  Future<Map<String, dynamic>> practicePack(String id) async {
    practiceCalls++;
    if (practiceFails) throw Exception('Practice pack unavailable');
    return pack;
  }

  @override
  Future<Map<String, dynamic>> practiseSkill(String id, String skill) async {
    practised.add(skill);
    pack = {
      ...pack,
      'skills': [
        for (final row in pack['skills'] as List)
          {
            ...row as Map<String, dynamic>,
            if (row['skill'] == skill) 'practised_at': '2026-11-08',
          },
      ],
    };
    return pack;
  }

  @override
  Future<Catalog> catalog() async => const Catalog(
    [
      FieldOption('Data & Artificial Intelligence', [
        RoleOption('data-analyst', 'Data Analyst'),
      ]),
    ],
    {'entry': 'Internship / Fresh Graduate', 'junior': 'Junior'},
  );

  // What the fake task reports on each poll, then 'completed'.
  List<Map<String, dynamic>> taskSteps = [];
  final List<Map<String, dynamic>> savedProfiles = [];
  int taskPolls = 0;

  @override
  Future<Map<String, dynamic>> startAnalysis({
    required Uint8List bytes,
    required String fileName,
    required String roleId,
    required String level,
    required bool useLlm,
  }) async => {'id': 't1', 'status': 'pending', 'step': 'Waiting to start'};

  @override
  Future<Map<String, dynamic>> task(String id) async {
    taskPolls++;
    if (taskPolls <= taskSteps.length) return taskSteps[taskPolls - 1];
    return {'id': id, 'status': 'completed', 'entry': sampleEntry()};
  }

  @override
  Future<Map<String, dynamic>> saveProfile(
    String id,
    Map<String, dynamic> profile,
  ) async {
    savedProfiles.add(profile);
    final entry = entries.firstWhere((e) => e['id'] == id);
    return {
      ...entry,
      'profile': profile,
      'profile_edited_at': '2026-10-25T09:30:00+00:00',
      'assessment': {
        ...(entry['assessment'] as Map).cast<String, dynamic>(),
        'score': 81,
      },
    };
  }

  @override
  Future<Map<String, dynamic>> usage() async => {
    'used_today': 3,
    'daily_limit': null,
    'left_today': null,
    'monthly_alert': false,
    'monthly_limited': false,
  };

  @override
  Future<List<Map<String, dynamic>>> logbook() async => [
    for (final e in entries)
      {
        'id': e['id'],
        'created_at': e['created_at'],
        'file_name': e['file']['name'],
        'role': e['role']['title'],
        'level': e['level'],
        'score': e['fit']['score'],
        'label': e['fit']['label'],
        'top_direction': 'Data Science',
        'with_advice': false,
      },
  ];

  @override
  Future<Map<String, dynamic>> entry(String id) async =>
      entries.firstWhere((e) => e['id'] == id);

  @override
  Future<Map<String, dynamic>> advice(String id) async => {
    'advice': {'summary': 'Great start.'},
    'advice_error': null,
  };

  final List<({String level, List<String> skills})> whatIfCalls = [];
  final List<bool> feedbackSent = [];

  @override
  Future<Map<String, dynamic>> whatIf(
    String id, {
    required String level,
    List<String> skills = const [],
  }) async {
    whatIfCalls.add((level: level, skills: skills));
    final base = (entries.firstWhere((e) => e['id'] == id)['assessment'] as Map)
        .cast<String, dynamic>();
    return {
      ...base,
      'score': (base['score'] as int) + 6 * skills.length,
      'level': level,
    };
  }

  @override
  Future<void> feedback(
    String id, {
    required String section,
    required bool helpful,
  }) async => feedbackSent.add(helpful);
}

Map<String, dynamic> sampleEntry() => {
  'id': '20261018-120000-abc123',
  'created_at': '2026-10-18T12:00:00+00:00',
  'file': {
    'name': 'aina.pdf',
    'kind': 'pdf',
    'method': 'pdf-text',
    'pages': 1,
    'ocr_pages': 0,
    'warnings': [],
    'words': 120,
  },
  'text': 'Aina Rahman - Data Analyst',
  'role': {
    'id': 'data-analyst',
    'title': 'Data Analyst',
    'field': 'Data & Artificial Intelligence',
  },
  'level': 'junior',
  'level_label': 'Junior',
  'fit': {
    'score': 82,
    'label': 'Strong match',
    'parts': {'skills': 0.8, 'experience': 0.9, 'education': 1.0},
    'matched': [
      {'name': 'SQL', 'source': 'market'},
    ],
    'missing': [
      {'name': 'Tableau', 'source': 'tool'},
    ],
    'soft_skills': [],
    'years_estimate': 2.0,
    'notes': [],
  },
  'directions': {
    'model_version': 'v2',
    'items': [
      {'name': 'Data Science', 'label': 'Data Science', 'probability': 0.75},
    ],
  },
  'advice_requested': false,
  'advice': null,
  'advice_error': null,
  'timings': {'extract_ms': 40, 'fit_ms': 5, 'directions_ms': 20},
};

Map<String, dynamic> sampleEntryV2() => {
  'format': 2,
  'id': '20261018-130000-def456',
  'created_at': '2026-10-18T13:00:00+00:00',
  'file': {
    'name': 'aina.pdf',
    'kind': 'pdf',
    'method': 'pdf-text',
    'pages': 1,
    'ocr_pages': 0,
    'warnings': [],
    'words': 120,
  },
  'markdown': '## Experience\n- Data Analyst',
  'clean_markdown': '## Experience\n- Data Analyst',
  'profile': {
    'headline': 'Data Analyst',
    'skills': ['SQL'],
    'soft_skills': [],
    'experience': [
      {
        'title': 'Data Analyst',
        'organisation': 'Maybank',
        'start': '2023-01',
        'end': 'present',
        'type': 'full-time',
        'highlights': [],
      },
    ],
    'education': [
      {
        'level': 'Bachelor',
        'field': 'Statistics',
        'institution': 'UTeM',
        'end_year': 2022,
      },
    ],
    'certifications': [],
    'languages': ['English', 'Malay'],
    'uncertain': [],
  },
  'profile_error': null,
  'role': {
    'id': 'data-analyst',
    'title': 'Data Analyst',
    'field': 'Data & Artificial Intelligence',
  },
  'level': 'junior',
  'level_label': 'Junior',
  'assessment': {
    'score': 74,
    'label': 'Good match',
    'basic_mode': false,
    'parts': {
      'skills': {
        'score': 0.7,
        'weight': 0.8,
        'reasons': ['You show 2 of 3 core skills.'],
      },
      'experience': {
        'score': null,
        'weight': 0,
        'reasons': ['We could not read the dates of your work history.'],
      },
      'education': {'score': 1.0, 'weight': 0.2, 'reasons': []},
    },
    'core_found': ['SQL', 'Excel'],
    'core_missing': ['Tableau'],
    'bonus_found': [],
    'bonus_missing': ['Python'],
    'soft_skills': [],
    'relevant_years': null,
    'total_years': null,
    'suggested_level': null,
    'notes': [],
    'skills_detail': [
      {
        'name': 'SQL',
        'core': true,
        'share': 58,
        'found': 'work',
        'evidence': {'where': 'Maybank', 'text': 'Built SQL reports'},
      },
      {
        'name': 'Excel',
        'core': true,
        'share': 40,
        'found': 'listed',
        'evidence': {'where': 'Skills', 'text': 'Excel'},
      },
      {
        'name': 'Tableau',
        'core': true,
        'share': 35,
        'found': null,
        'evidence': null,
        'gain': 6,
      },
      {
        'name': 'Python',
        'core': false,
        'share': 30,
        'found': null,
        'evidence': null,
        'gain': 3,
      },
    ],
  },
  'level_scores': {
    'entry': 80,
    'junior': 74,
    'mid': 60,
    'senior': 45,
    'lead': 40,
  },
  'related_roles': [
    {
      'id': 'business-analyst',
      'title': 'Business Analyst',
      'score': 68,
      'label': 'Good match',
      'to_add': ['Requirements'],
    },
  ],
  'feedback': [],
  'directions': {
    'model_version': 'v2',
    'items': [
      {'name': 'Data Science', 'label': 'Data Science', 'probability': 0.75},
    ],
  },
  'advice_requested': false,
  'advice': null,
  'advice_error': null,
  'timings': {
    'read_ms': 40,
    'profile_ms': 2000,
    'score_ms': 5,
    'directions_ms': 20,
  },
};

Map<String, dynamic> sampleCoachRun({
  String waiting = 'reply',
  int modelCalls = 2,
  bool failedTurns = false,
}) => {
  'id': 'coach-1',
  'goal': 'Junior Data Analyst within 3 months',
  'model_calls': modelCalls,
  'turns': [
    for (var i = 1; i <= modelCalls; i++) {'n': i, 'ok': !failedTurns},
  ],
  'updated_at': '2026-11-08T09:30:00+00:00',
  'waiting_for': waiting,
  'steps': [
    {
      'tool': 'assess_fit',
      'result_summary': 'SQL is covered.',
      'why_next': 'Check which skill to practise next.',
      'status': 'ok',
    },
  ],
  'reply': 'Try a small Tableau project.',
  'draft': waiting == 'plan'
      ? {
          'steps': [
            {'task': 'Build a Tableau project', 'weeks': 2},
          ],
        }
      : null,
};
