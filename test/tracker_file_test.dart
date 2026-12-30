import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:preconnect/model/course_marks.dart';
import 'package:preconnect/model/json_check.dart';
import 'package:preconnect/model/tracker_file.dart';

final _fixture = File('test/fixtures/tracker_file.json').readAsBytesSync();

const _current = ['CSE320', 'CSE421', 'MAT216', 'PHY112', 'SOC101'];

TrackerPlan _plan(
  Object? json, {
  List<String> current = const ['CSE110'],
  Set<String> filled = const {},
  Set<String> marked = const {},
}) => TrackerFile.decode(
  utf8.encode(jsonEncode(json)),
).plan(current: current, filled: filled, marked: marked);

Map<String, dynamic> _component(
  String name,
  String score,
  String outOf,
  String weight,
) => {'name': name, 'score': score, 'outOf': outOf, 'weight': weight};

Map<String, dynamic> _file(
  List<Map<String, dynamic>> components, {
  Map<String, dynamic> extra = const {},
  Map<String, dynamic> top = const {},
}) => {
  'version': 4,
  'semesters': [
    {
      'name': 'Fall 2026',
      'courses': [
        {
          'name': 'cse 110 Programming',
          'credits': '3',
          'components': components,
          ...extra,
        },
      ],
    },
  ],
  ...top,
};

Matcher _rejects(String message) =>
    throwsA(isA<FileException>().having((e) => e.message, 'message', message));

void main() {
  test('a tracker file keeps the same marks and percentage', () {
    final plan = TrackerFile.decode(
      _fixture,
    ).plan(current: _current, filled: {'MAT216'}, marked: {'MAT216'});
    expect(plan.added, ['CSE320']);
    expect(plan.replaced, ['MAT216']);
    final course = plan.courses['CSE320']!;
    expect(course.marks.parts.map((part) => part.name), [
      'Attendance',
      'Quiz',
      'Assignment',
      'Mid',
      'Final',
      'Bonus',
    ]);
    expect(course.marks.parts[1].scores, hasLength(3));
    expect(course.marks.parts[2].weight, 10);
    expect(course.marks.pace, closeTo(82, 1e-9));
    expect(course.marks.grade, 'B+');
    expect(course.target, 'B+');
    expect(course.pickedGrade, isNull);
    expect(plan.courses['MAT216']!.pickedGrade, 'B+');
    expect(plan.courses['MAT216']!.marks.pace, closeTo(60, 1e-9));
    expect(plan.skipped, {
      'CSE421':
          'Weights add up to 90, not 100. Fix it in the tracker and export again.',
      'PHY112': 'It is marked as retaken in the tracker.',
    });
    expect(plan.notTaking, ['ENG101']);
    expect(plan.notes, [
      '1 course without a course code skipped.',
      'Due dates are not kept yet.',
    ]);
    expect(plan.describe(), contains('REPLACES what you have for: MAT216.'));
  });

  test('old files, custom scales and files with no marks', () {
    final old = _plan([
      {
        'name': 'Fall 2026',
        'courses': [
          {
            'name': 'CSE110',
            'components': [
              _component('Mid', '30', '', '40'),
              _component('Final', '', '', '60'),
            ],
          },
        ],
      },
    ]);
    expect(old.courses['CSE110']!.marks.pace, closeTo(75, 1e-9));
    expect(old.courses['CSE110']!.marks.parts.first.scores.first.outOf, 40);

    final custom = _plan(
      _file(
        [_component('Final', '', '100', '100')],
        top: {
          'scale': [
            [80, 'A', 4.0, false],
          ],
        },
      ),
    );
    expect(custom.notes, ['PreConnect uses its own grade cut-offs.']);

    final empty = _plan(
      _file([_component('Final', '', '100', '100')]),
      filled: {'CSE110'},
      marked: {'CSE110'},
    );
    expect(empty.courses, isEmpty);
    expect(empty.skipped['CSE110'], contains('yours are kept'));
  });

  test('what cannot be held is skipped or said', () {
    for (final (score, reason) in [
      ('-1', 'It has a negative mark.'),
      ('2000', 'It has a mark above 1000.'),
    ]) {
      final plan = _plan(_file([_component('Final', score, '100', '100')]));
      expect(plan.courses, isEmpty);
      expect(plan.skipped['CSE110'], reason);
    }
    final over = _plan(
      _file(
        [_component('Final', '12', '10', '100')],
        extra: {'bonusMarks': '-2'},
      ),
    );
    expect(over.courses['CSE110']!.marks.pace, 100);
    expect(over.notes, [
      'CSE110: A mark above full marks counts as full marks here.',
      'CSE110: Negative bonus marks were left out.',
    ]);
  });

  test('a broken or newer file is rejected', () {
    expect(
      () => TrackerFile.decode(utf8.encode('{oops')),
      _rejects('This is not a Grade Tracker file.'),
    );
    for (final json in [
      {'version': 9, 'semesters': <Object>[]},
    ]) {
      expect(
        () => _plan(json),
        _rejects('Update PreConnect to use this Grade Tracker file.'),
      );
    }
    for (final json in [
      {'semesters': <Object>[]},
      {'version': 4, 'semesters': 3},
      _file([
        {'name': true},
      ]),
      _file([
        {..._component('Mid', '1', '1', '1'), 'group': 'nope'},
      ]),
      _file(
        const [],
        extra: {
          'bestOf': {
            'quiz': {'count': 11, 'weight': '10'},
          },
        },
      ),
    ]) {
      expect(
        () => _plan(json),
        _rejects('This is not a Grade Tracker file.'),
        reason: jsonEncode(json),
      );
    }
    expect(
      () => checkFileSize(kImportFileLimit + 1),
      _rejects('This file is too large to import.'),
    );
  });

  test('groups are read from names like the tracker does', () {
    expect(
      [
        'CT2',
        'Lab Final',
        'Final Project',
        'Project Presentation',
        'HW 3',
        'Midterm',
        'Participation',
        'Term Paper',
      ].map(inferGroup),
      [
        'quiz',
        'lab',
        'project',
        'presentation',
        'assignment',
        'midterm',
        'attendance',
        'other',
      ],
    );
  });

  test('an export reads back with the same marks', () {
    const marks = CourseMarks([
      MarkPart(
        name: 'Quiz',
        weight: 10,
        best: 1,
        scores: [MarkScore(got: 4, outOf: 10), MarkScore(outOf: 10)],
      ),
      MarkPart(
        name: 'Class Test',
        weight: 10,
        best: 2,
        scores: [
          MarkScore(got: 9, outOf: 10),
          MarkScore(got: 7, outOf: 10),
          MarkScore(got: 1, outOf: 10),
        ],
      ),
      MarkPart(
        name: 'Assignment',
        weight: 10,
        scores: [
          MarkScore(got: 3, outOf: 5),
          MarkScore(outOf: 5),
          MarkScore(got: 5, outOf: 5),
        ],
      ),
      MarkPart(
        name: 'Final',
        weight: 70,
        scores: [MarkScore(got: 80, outOf: 70)],
      ),
      MarkPart(
        name: kBonusPart,
        weight: 4,
        scores: [MarkScore(got: 2, outOf: 4)],
      ),
    ]);
    final (content, gradeOnly) = trackerExport([
      (
        name: 'Spring 2025',
        courses: const [
          TrackerEntry(
            code: 'CSE110',
            title: 'Programming',
            credits: '3',
            points: 2.0,
            quick: true,
            retaken: true,
          ),
        ],
      ),
      (
        name: 'Fall 2026',
        courses: const [
          TrackerEntry(
            code: 'CSE110',
            title: 'Programming',
            credits: '3',
            marks: marks,
            target: 'A-',
          ),
        ],
      ),
    ]);
    expect(gradeOnly, isEmpty);
    final json = jsonDecode(content) as Map<String, dynamic>;
    expect(json['version'], 4);
    final exported = (json['semesters'] as List).last['courses'].first as Map;
    expect((exported['bestOf'] as Map).keys, ['quiz', 'other', 'assignment']);
    expect(exported['bonusMarks'], '2');
    final plan = TrackerFile.decode(
      utf8.encode(content),
    ).plan(current: ['CSE110'], filled: {}, marked: {});
    final back = plan.courses['CSE110']!;
    expect(back.marks.pace, closeTo(marks.pace!, 1e-9));
    expect(back.marks.weight, closeTo(100, 1e-9));
    expect(back.target, 'A-');

    final plain = trackerExport([
      (
        name: 'Fall 2026',
        courses: const [
          TrackerEntry(code: 'CSE111', title: '', credits: '3', points: null),
        ],
      ),
    ]).$1;
    expect((jsonDecode(plain) as Map)['version'], 2);
  });
}
