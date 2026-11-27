part of 'admin_workspace.dart';

extension _AdminAlerts on _AdminWorkspaceState {
  Widget _usage() => _source('usage', 'Preparation usage', (data) {
    final usage = data['ai_usage'];
    if (usage is! Map || usage['available'] != true) {
      return const Text('Usage unavailable');
    }
    return KeyFactsGrid(
      facts: {
        'Period': usage['month'],
        'Requests': usage['requests'],
        'Errors': usage['errors'],
        'Input tokens': usage['prompt_tokens'],
        'Output tokens': usage['completion_tokens'],
      },
    );
  });
}
