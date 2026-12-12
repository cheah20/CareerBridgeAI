final _bullet = RegExp(r'^(?:[-*•–·]|\d{1,2}[.)])\s+');
final _headings = {
  'about': RegExp(
    r'^(about( the)?( role| job)?|(role|job) description|description|overview|summary)$',
    caseSensitive: false,
  ),
  'duties': RegExp(
    r"^((key )?(responsibilities|duties)|what you('ll| will) do)$",
    caseSensitive: false,
  ),
  'needs': RegExp(
    r"^(((minimum|basic|key) )?(requirements|qualifications)|what you('ll| will) need|what we('re| are) looking for)$",
    caseSensitive: false,
  ),
};

// The description is one free-text field, so the page cuts it at heading lines
// and turns each line or bullet into a list item. Text before any heading is
// the role description; the education requirement joins the qualifications.
Map<String, List<String>> jobSections(String? description, String? education) {
  final sections = {
    'about': <String>[],
    'duties': <String>[],
    'needs': <String>[],
  };
  var current = 'about';
  for (final raw in (description ?? '').split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final title = line.replaceAll(RegExp(r'[*_#:]'), '').trim();
    final heading = _headings.entries.where((e) => e.value.hasMatch(title));
    if (heading.isNotEmpty) {
      current = heading.first.key;
    } else {
      sections[current]!.add(line.replaceFirst(_bullet, ''));
    }
  }
  for (final raw in (education ?? '').split('\n')) {
    final line = raw.trim().replaceFirst(_bullet, '');
    if (line.isNotEmpty) sections['needs']!.add(line);
  }
  return {
    for (final entry in sections.entries)
      if (entry.value.isNotEmpty) entry.key: entry.value,
  };
}
