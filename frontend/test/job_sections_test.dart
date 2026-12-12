import 'package:careerbridge_ai/features/jobs/job_sections.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('headings cut the description and bullets become items', () {
    final sections = jobSections(
      'Build tools for analysts.\n'
      '\n'
      'Key responsibilities:\n'
      '- Write SQL reports\n'
      '• Present results\n'
      '1. Review data quality\n'
      '**Requirements**\n'
      '* Two years of analysis\n'
      '2) Clear writing',
      "Bachelor's degree in statistics",
    );
    expect(sections, {
      'about': ['Build tools for analysts.'],
      'duties': ['Write SQL reports', 'Present results', 'Review data quality'],
      'needs': [
        'Two years of analysis',
        'Clear writing',
        "Bachelor's degree in statistics",
      ],
    });
  });

  test('plain text without headings is the role description, one item per line', () {
    expect(jobSections('First line.\nSecond line.', null), {
      'about': ['First line.', 'Second line.'],
    });
  });

  test('headings match in any case and with a trailing colon', () {
    expect(
      jobSections('ABOUT THE ROLE:\nTeam work\nWhat you will do\nShip code\nWhat you will need:\nPatience', ''),
      {
        'about': ['Team work'],
        'duties': ['Ship code'],
        'needs': ['Patience'],
      },
    );
  });

  test('empty or blank input gives no sections and the education alone is a requirement', () {
    expect(jobSections(null, null), isEmpty);
    expect(jobSections('  \n ', ' '), isEmpty);
    expect(jobSections('', 'Diploma'), {
      'needs': ['Diploma'],
    });
  });

  test('a bullet marker inside a sentence is kept', () {
    expect(jobSections('Use C-- and 3D tools\n- 5-day week', null), {
      'about': ['Use C-- and 3D tools', '5-day week'],
    });
  });
}
