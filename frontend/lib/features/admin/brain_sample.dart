// Sample brain for preview mode, shaped like GET /admin/brain.
Map<String, dynamic> brainSample() {
  final now = DateTime.now().toUtc();
  String ago(int minutes) =>
      now.subtract(Duration(minutes: minutes)).toIso8601String();
  Map step(int n, String tool, String status, int ms) => {
    'n': n,
    'tool': tool,
    'status': status,
    'ms': ms,
    'tries': 1,
    'at': ago(10 - n),
    'summary': switch (status) {
      'ok' => 'Step completed',
      'waiting' => 'Waiting for a person',
      _ => 'Step could not finish',
    },
  };
  Map run(
    String id,
    String agent,
    String role,
    String lane,
    String status,
    List<Map> steps, {
    String kind = 'run',
    String? error,
  }) => {
    'id': id,
    'short': id.substring(0, 8),
    'kind': kind,
    'agent': agent,
    'role': role,
    'lane': lane,
    'status': status,
    'waiting_for': status == 'paused_for_approval' ? 'approval' : null,
    'started_at': ago(12),
    'updated_at': ago(steps.length),
    'finished_at': null,
    'ms': null,
    'model_calls': 2,
    'tokens': 900,
    'error': error,
    'steps': steps,
  };
  return {
    'now': now.toIso8601String(),
    'since': null,
    'online': true,
    'roles': [
      {'id': 'job_seeker', 'title': 'Job seeker'},
      {'id': 'recruiter', 'title': 'Recruiter'},
      {'id': 'admin', 'title': 'Admin'},
      {'id': 'shared', 'title': 'Shared'},
    ],
    'runs': [
      run('sample0001coach', 'career_coach', 'job_seeker', 'coach', 'done', [
        step(1, 'read_resume', 'ok', 120),
        step(2, 'classify_career', 'ok', 340),
        step(3, 'find_role', 'ok', 80),
        step(4, 'propose_plan', 'ok', 900),
      ]),
      run(
        'sample0002recruit',
        'recruitment',
        'recruiter',
        'recruitment',
        'paused_for_approval',
        [
          step(1, 'read_application', 'ok', 60),
          step(2, 'extract_job_skills', 'ok', 410),
          step(3, 'check_evidence', 'ok', 220),
          step(4, 'approval', 'waiting', 0),
        ],
      ),
      run(
        'sample0003scout',
        'scout',
        'job_seeker',
        'helper',
        'failed',
        [step(1, 'scout', 'failed', 0)],
        kind: 'task',
        error: 'unavailable',
      ),
      run('sample0004patrol', 'admin_patrol', 'admin', 'patrol', 'done', [
        step(1, 'approval', 'blocked', 0),
      ], kind: 'patrol'),
    ],
    'events': [
      {
        'id': 'event:sample0005',
        'short': 'sample00',
        'kind': 'event',
        'type': 'job_published',
        'role': 'shared',
        'status': 'done',
        'at': ago(3),
      },
      {
        'id': 'analysis:sample0006',
        'short': 'sample00',
        'kind': 'analysis',
        'role': 'job_seeker',
        'status': 'completed',
        'at': ago(5),
      },
    ],
    'needs_review': [
      {
        'id': 'sample0002recruit',
        'short': 'sample00',
        'kind': 'run',
        'agent': 'recruitment',
        'reason': 'approval',
        'at': ago(4),
      },
    ],
    'stats': {
      'runs_today': 4,
      'waiting': 1,
      'failed_today': 1,
      'model_calls_today': 6,
      'analyses_today': 1,
      'applications_today': 0,
      'last_tick': ago(2),
      'last_patrol': ago(1),
    },
  };
}
