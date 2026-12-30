import 'dart:convert';

import 'package:preconnect/model/course_marks.dart';
import 'package:preconnect/model/json_check.dart';
import 'package:preconnect/tools/string_utils.dart';

const String kTrackerFileName = 'semester-data.json';
const int kTrackerVersion = 4;

const String _invalid = 'This is not a Grade Tracker file.';
const String _newer = 'Update PreConnect to use this Grade Tracker file.';
const double _weightSlack = 1e-6;
const int _partLimit = 40;
const int _scoreLimit = 50;
const int _nameLimit = 100;
const double _markLimit = 1000;
const int _bestLimit = 10;

const Map<String, String> _groupNames = {
  'attendance': 'Attendance',
  'quiz': 'Quiz',
  'assignment': 'Assignment',
  'project': 'Project',
  'presentation': 'Presentation',
  'lab': 'Lab',
  'other': 'Other',
  'midterm': 'Mid',
  'final': 'Final',
};

const List<String> _spareGroups = [
  'other',
  'presentation',
  'project',
  'assignment',
  'lab',
  'quiz',
  'attendance',
  'midterm',
  'final',
];

const List<String> _usualNames = [
  'Attendance',
  'Participation',
  'Quiz',
  'Classwork',
  'Assignment',
  'Mid',
  'Final',
  'Project',
  'Presentation',
  'Performance',
  'Research Report',
  'Term Paper',
  'Viva',
  'Lab',
  'Lab Attendance',
  'Lab Performance',
  'Lab Task',
  'Lab Assignment',
  'Lab Quiz',
  'Lab Report',
  'Lab Test',
  'Lab Final',
];

const Map<String, String> _aliases = {
  'quizzes': 'Quiz',
  'quizes': 'Quiz',
  'assignments': 'Assignment',
  'midterm': 'Mid',
  'mid term': 'Mid',
  'mids': 'Mid',
  'final exam': 'Final',
  'finals': 'Final',
  'labs': 'Lab',
  'projects': 'Project',
};

const Map<String, double> _points = {
  'A+': 4.0,
  'A': 4.0,
  'A-': 3.7,
  'B+': 3.3,
  'B': 3.0,
  'B-': 2.7,
  'C+': 2.3,
  'C': 2.0,
  'C-': 1.7,
  'D+': 1.3,
  'D': 1.0,
  'D-': 0.7,
  'F': 0.0,
};

const List<(num, String, num, bool)> _usualScale = [
  (97, 'A+', 4.0, false),
  (90, 'A', 4.0, true),
  (85, 'A-', 3.7, true),
  (80, 'B+', 3.3, true),
  (75, 'B', 3.0, true),
  (70, 'B-', 2.7, true),
  (65, 'C+', 2.3, true),
  (60, 'C', 2.0, true),
  (57, 'C-', 1.7, true),
  (55, 'D+', 1.3, true),
  (52, 'D', 1.0, true),
  (50, 'D-', 0.7, true),
];

final List<(String, RegExp)> _groupWords = [
  ('lab', RegExp(r'\b(labs?|laboratory)\b')),
  ('presentation', RegExp(r'\b(presentations?|viva)\b')),
  ('project', RegExp(r'\bprojects?\b')),
  ('quiz', RegExp(r'\b(quiz|quizzes|quizes|ct|class tests?)\b')),
  ('assignment', RegExp(r'\b(assignments?|assign|assgn|asgn|homeworks?|hw)\b')),
  ('midterm', RegExp(r'\b(mid|mids|midterms?)\b')),
  ('final', RegExp(r'\bfinals?\b')),
  ('attendance', RegExp(r'\b(attendance|participation)\b')),
];

final RegExp _letters = RegExp('[a-z]+');
final RegExp _numberText = RegExp(r'^-?(\d+|\d*\.\d+)([eE][+-]?\d+)?$');
final RegExp _leadingCode = RegExp(
  r'^\s*[A-Z]{2,4}[ -]?\d{3}[A-Z]?(?![A-Za-z0-9])',
  caseSensitive: false,
);
final RegExp _codeGap = RegExp(r'[\s-]');
final RegExp _yearWord = RegExp(r'^(\d{4}|\d{2})$');
final RegExp _dateText = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final RegExp _trailingNumber = RegExp(r'[\s#.\-_]*\d+\s*$');

String inferGroup(String name) {
  final words = _letters
      .allMatches(name.toLowerCase())
      .map((match) => match[0])
      .join(' ');
  for (final (group, pattern) in _groupWords) {
    if (pattern.hasMatch(words)) return group;
  }
  return 'other';
}

double? trackerNumber(String text) {
  if (!_numberText.hasMatch(text)) return null;
  final value = double.parse(text);
  return value.isFinite ? value : null;
}

String normalCode(String code) => code.replaceAll(_codeGap, '').toUpperCase();

String? trackerCode(String name) {
  final match = _leadingCode.firstMatch(name)?[0];
  return match == null ? null : normalCode(match);
}

(int, int) _semesterOrder(String name) {
  final lower = name.toLowerCase();
  final word = lower.split(' ').where(_yearWord.hasMatch).firstOrNull;
  if (word == null) return (-1, 0);
  final year = (word.length == 2 ? 2000 : 0) + int.parse(word);
  final term = lower.contains('fall')
      ? 3
      : lower.contains('summer')
      ? 2
      : lower.contains('spring')
      ? 1
      : 0;
  return (year, term);
}

Never _fail() => throw const FileException(_invalid);

Map<dynamic, dynamic> _object(Object? value) => value is Map ? value : _fail();

List<Map<dynamic, dynamic>> _objects(Object? value) =>
    value is List ? [for (final item in value) _object(item)] : _fail();

String _text(Object? value, [String fallback = '']) => switch (value) {
  null => fallback,
  final String text => text,
  final num number => _plain(number.toDouble()),
  _ => _fail(),
};

String _plain(double value) =>
    value == value.roundToDouble() && value.abs() < 1e15
    ? value.toStringAsFixed(0)
    : value.toString();

String _group(Object? value) =>
    value is String && _groupNames.containsKey(value) ? value : _fail();

class _Component {
  const _Component(
    this.name,
    this.score,
    this.outOf,
    this.weight,
    this.group,
    this.hasDue,
  );

  factory _Component.fromJson(
    Map<dynamic, dynamic> json, {
    required bool first,
  }) {
    final weight = _text(json['weight']);
    var outOf = _text(json['outOf']);
    if (first && outOf.isEmpty) outOf = weight;
    final group = json['group'];
    final due = json['due'];
    final hasDue = due != null && due != '';
    if (hasDue) {
      if (due is! String || !_dateText.hasMatch(due)) _fail();
      final date = DateTime.tryParse('${due}T00:00:00Z');
      if (date == null || !date.toIso8601String().startsWith(due)) _fail();
    }
    final name = _text(json['name']);
    return _Component(
      name,
      trackerNumber(_text(json['score'])),
      trackerNumber(outOf),
      trackerNumber(weight),
      group == null ? inferGroup(name) : _group(group),
      hasDue,
    );
  }

  final String name;
  final double? score;
  final double? outOf;
  final double? weight;
  final String group;
  final bool hasDue;

  bool get isMarked => score != null && (outOf ?? 0) > 0;
}

typedef _BestOf = ({int count, double? weight});

class _Course {
  const _Course({
    required this.semester,
    required this.name,
    required this.components,
    required this.bestOf,
    required this.manualCgpa,
    required this.bonus,
    required this.quick,
    required this.retaken,
    required this.target,
  });

  factory _Course.fromJson(
    Map<dynamic, dynamic> json,
    String semester, {
    required bool first,
  }) {
    final manual = _text(json['manualCGPA']);
    final mode = json['mode'];
    final retaken = json['retaken'];
    if (retaken != null && retaken is! bool) _fail();
    final bestOf = <String, _BestOf>{};
    if (json['bestOf'] != null) {
      for (final MapEntry(:key, :value) in _object(json['bestOf']).entries) {
        final entry = _object(value);
        final count = entry['count'];
        if (count is! num ||
            count % 1 != 0 ||
            count < 1 ||
            count > _bestLimit) {
          _fail();
        }
        bestOf[_group(key)] = (
          count: count.toInt(),
          weight: trackerNumber(_text(entry['weight'])),
        );
      }
    }
    _text(json['credits']);
    return _Course(
      semester: semester,
      name: _text(json['name']),
      components: [
        for (final component in _objects(json['components'] ?? const []))
          _Component.fromJson(component, first: first),
      ],
      bestOf: bestOf,
      manualCgpa: trackerNumber(manual),
      bonus: trackerNumber(_text(json['bonusMarks'], '0')) ?? 0,
      quick: mode == 'quick' || mode != 'detailed' && manual.isNotEmpty,
      retaken: retaken == true,
      target: _text(json['target']),
    );
  }

  final String semester;
  final String name;
  final List<_Component> components;
  final Map<String, _BestOf> bestOf;
  final double? manualCgpa;
  final double bonus;
  final bool quick;
  final bool retaken;
  final String target;

  String? get pickedGrade {
    final points = manualCgpa;
    if (!quick || points == null) return null;
    for (final MapEntry(:key, :value) in _points.entries) {
      if (key != 'A+' && (value - points).abs() < 1e-9) return key;
    }
    return null;
  }
}

class TrackerMarks {
  const TrackerMarks({
    required this.marks,
    required this.target,
    required this.pickedGrade,
  });

  final CourseMarks marks;
  final String target;
  final String? pickedGrade;
}

class TrackerPlan {
  const TrackerPlan({
    required this.courses,
    required this.added,
    required this.replaced,
    required this.skipped,
    required this.notTaking,
    required this.notes,
  });

  final Map<String, TrackerMarks> courses;
  final List<String> added;
  final List<String> replaced;
  final Map<String, String> skipped;
  final List<String> notTaking;
  final List<String> notes;

  String describe() {
    String list(List<String> codes) => codes.join(', ');
    return [
      if (courses.isEmpty)
        'No course in this file matches your current courses.',
      if (added.isNotEmpty) 'Adds marks to: ${list(added)}.',
      if (replaced.isNotEmpty) 'REPLACES what you have for: ${list(replaced)}.',
      if (skipped.isNotEmpty)
        [
          'Not imported:',
          for (final MapEntry(:key, :value) in skipped.entries) '$key: $value',
        ].join('\n'),
      if (notTaking.isNotEmpty)
        'Skipped because you are not taking them now: ${list(notTaking)}.',
      ...notes,
      if (courses.isNotEmpty) 'Nothing else in the calculator changes.',
    ].join('\n\n');
  }
}

class TrackerFile {
  const TrackerFile._(this._courses, this._customScale);

  factory TrackerFile.fromJson(Object? json) {
    final first = json is List;
    var customScale = false;
    final Object? semesters;
    if (first) {
      semesters = json;
    } else {
      final data = _object(json);
      final version = data['version'];
      if (version is num && version > kTrackerVersion) {
        throw const FileException(_newer);
      }
      if (version != 2 && version != 3 && version != kTrackerVersion) _fail();
      final scale = data['scale'];
      if (scale != null) customScale = !_isUsualScale(scale);
      semesters = data['semesters'];
    }
    return TrackerFile._([
      for (final semester in _objects(semesters))
        for (final course in _objects(semester['courses']))
          _Course.fromJson(course, _text(semester['name']), first: first),
    ], customScale);
  }

  factory TrackerFile.decode(List<int> bytes) {
    checkFileSize(bytes.length);
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      _fail();
    }
    return TrackerFile.fromJson(json);
  }

  final List<_Course> _courses;
  final bool _customScale;

  TrackerPlan plan({
    required List<String> current,
    required Set<String> filled,
    required Set<String> marked,
  }) {
    final latest = <String, _Course>{};
    final retakenOnly = <String>{};
    final unnamed = <String>[];
    for (final course in _courses) {
      final code = trackerCode(course.name);
      if (code == null) {
        unnamed.add(course.name.trim());
        continue;
      }
      if (course.retaken) {
        retakenOnly.add(code);
        continue;
      }
      final known = latest[code];
      if (known == null || !_isBefore(course, known)) latest[code] = course;
    }

    final courses = <String, TrackerMarks>{};
    final added = <String>[];
    final replaced = <String>[];
    final skipped = <String, String>{};
    final extras = <String>{};
    var hasDue = false;
    final wanted = <String>{};
    for (final code in current) {
      final key = normalCode(code);
      wanted.add(key);
      final course = latest[key];
      if (course == null) {
        if (retakenOnly.contains(key)) {
          skipped[code] = 'It is marked as retaken in the tracker.';
        }
        continue;
      }
      if (course.quick && course.components.isEmpty) {
        skipped[code] = 'The tracker has only a grade point for it, no marks.';
        continue;
      }
      final notes = <String>[];
      final (marks, problem) = _convert(course, notes);
      if (marks == null) {
        skipped[code] = problem!;
        continue;
      }
      final picked = course.pickedGrade;
      if (marks.graded == 0 && picked == null && marked.contains(code)) {
        skipped[code] = 'The file has no marks for it, so yours are kept.';
        continue;
      }
      courses[code] = TrackerMarks(
        marks: marks,
        target: kTargetGrades.contains(course.target)
            ? course.target
            : kDefaultTarget,
        pickedGrade: picked,
      );
      (filled.contains(code) ? replaced : added).add(code);
      hasDue = hasDue || course.components.any((item) => item.hasDue);
      extras.addAll([for (final note in notes) '$code: $note']);
    }

    return TrackerPlan(
      courses: courses,
      added: added,
      replaced: replaced,
      skipped: skipped,
      notTaking: {
        for (final code in latest.keys)
          if (!wanted.contains(code)) code,
      }.toList()..sort(compareNaturalText),
      notes: [
        if (unnamed.isNotEmpty)
          '${countLabel(unnamed.length, 'course')} without a course code skipped.',
        ...extras,
        if (hasDue) 'Due dates are not kept yet.',
        if (_customScale) 'PreConnect uses its own grade cut-offs.',
      ],
    );
  }
}

bool _isBefore(_Course course, _Course other) {
  final (year, term) = _semesterOrder(course.semester);
  final (otherYear, otherTerm) = _semesterOrder(other.semester);
  return year != otherYear ? year < otherYear : term < otherTerm;
}

bool _isUsualScale(Object? scale) {
  if (scale is! List || scale.length != _usualScale.length) return false;
  for (final (index, (cutoff, letter, points, rounds)) in _usualScale.indexed) {
    final row = scale[index];
    if (row is! List ||
        row.length != 4 ||
        row[0] != cutoff ||
        row[1] != letter ||
        row[2] != points ||
        row[3] != rounds) {
      return false;
    }
  }
  return true;
}

String _stem(String name) => name.trim().replaceFirst(_trailingNumber, '');

String _partName(String raw, String group, Set<String> used) {
  var name = raw.trim();
  if (name.isEmpty) name = _groupNames[group]!;
  final lower = name.toLowerCase();
  name =
      _aliases[lower] ??
      _usualNames.where((usual) => usual.toLowerCase() == lower).firstOrNull ??
      name;
  if (name.toLowerCase() == kBonusPart.toLowerCase()) name = 'Bonus Marks';
  if (name.length > _nameLimit - 4) {
    name = name.substring(0, _nameLimit - 4).trim();
  }
  var unique = name;
  for (var i = 2; !used.add(unique); i++) {
    unique = '$name $i';
  }
  return unique;
}

(CourseMarks?, String?) _convert(_Course course, List<String> notes) {
  const negativeWeight = 'It has a negative weight.';
  var total = 0.0;
  final plain = <_Component>[];
  for (final component in course.components) {
    if (course.bestOf.containsKey(component.group)) continue;
    final weight = component.weight;
    if (weight == null || weight == 0) {
      if (component.score != null) {
        notes.add('A mark with no weight was left out.');
      }
      continue;
    }
    if (weight < 0) return (null, negativeWeight);
    total += weight;
    plain.add(component);
  }
  for (final MapEntry(:key, :value) in course.bestOf.entries) {
    final weight = value.weight;
    if (weight == null || weight == 0) {
      if (course.components.any((c) => c.group == key && c.isMarked)) {
        notes.add('Best-of marks with no weight were left out.');
      }
      continue;
    }
    if (weight < 0) return (null, negativeWeight);
    total += weight;
  }
  if ((total - 100).abs() > _weightSlack) {
    final shown = formatMarks(total);
    return (
      null,
      'Weights add up to $shown, not 100. Fix it in the tracker and export again.',
    );
  }

  String? problem;
  MarkScore score(_Component? component, double fallback) {
    final outOf = component?.outOf;
    final got = component?.score;
    final total = outOf != null && outOf > 0 ? outOf : fallback;
    if (total > _markLimit) problem = 'It has a mark above 1000.';
    if (component == null || got == null) return MarkScore(outOf: total);
    if (!component.isMarked) {
      notes.add('A mark without an "Out Of" was left blank.');
      return MarkScore(outOf: total);
    }
    if (got < 0) problem = 'It has a negative mark.';
    if (got > _markLimit) problem = 'It has a mark above 1000.';
    if (got > total) {
      notes.add('A mark above full marks counts as full marks here.');
    }
    return MarkScore(got: got, outOf: total);
  }

  final used = <String>{};
  final parts = <MarkPart>[];
  final merged = <(String, String, double), List<_Component>>{};
  for (final component in plain) {
    final stem = _stem(component.name);
    merged
        .putIfAbsent((
          component.group,
          stem.toLowerCase(),
          component.weight!,
        ), () => [])
        .add(component);
  }
  final done = <_Component>{};
  final placed = <String>{};
  void addBestOf(String group) {
    final entry = course.bestOf[group]!;
    final weight = entry.weight;
    if (!placed.add(group) || weight == null || weight == 0) return;
    final items = [
      for (final component in course.components)
        if (component.group == group) component,
    ];
    final fallback = items.lastOrNull?.outOf;
    final usual = fallback != null && fallback > 0
        ? fallback
        : weight / entry.count;
    final scores = [
      for (final item in items) score(item, usual),
      for (var i = items.length; i < entry.count; i++) score(null, usual),
    ];
    final stems = {for (final item in items) _stem(item.name)};
    parts.add(
      MarkPart(
        name: _partName(stems.length == 1 ? stems.first : '', group, used),
        weight: weight,
        best: entry.count < scores.length ? entry.count : null,
        scores: scores,
      ),
    );
  }

  for (final component in course.components) {
    if (course.bestOf.containsKey(component.group)) {
      addBestOf(component.group);
      continue;
    }
    if (!plain.contains(component) || done.contains(component)) continue;
    final stem = _stem(component.name);
    var items =
        merged[(component.group, stem.toLowerCase(), component.weight!)]!;
    if (items.length > _scoreLimit) items = [component];
    done.addAll(items);
    final weight = double.parse(
      (component.weight! * items.length).toStringAsFixed(10),
    );
    parts.add(
      MarkPart(
        name: _partName(
          items.length > 1 ? stem : component.name,
          component.group,
          used,
        ),
        weight: weight,
        scores: [for (final item in items) score(item, component.weight!)],
      ),
    );
  }
  course.bestOf.keys.forEach(addBestOf);

  final bonus = course.bonus;
  if (bonus < 0) notes.add('Negative bonus marks were left out.');
  if (bonus > 100) return (null, 'It has more than 100 bonus marks.');
  if (bonus > 0) {
    parts.add(
      MarkPart(
        name: kBonusPart,
        weight: bonus,
        scores: [MarkScore(got: bonus, outOf: bonus)],
      ),
    );
  }

  if (problem != null) return (null, problem);
  if (parts.length > _partLimit ||
      parts.any((part) => part.scores.length > _scoreLimit)) {
    return (null, 'It has more parts or marks than PreConnect can hold.');
  }
  return (CourseMarks(parts), null);
}

class TrackerEntry {
  const TrackerEntry({
    required this.code,
    required this.title,
    required this.credits,
    this.points,
    this.quick = false,
    this.marks,
    this.target = kDefaultTarget,
    this.retaken = false,
  });

  final String code;
  final String title;
  final String credits;
  final double? points;
  final bool quick;
  final CourseMarks? marks;
  final String target;
  final bool retaken;
}

typedef TrackerSemester = ({String name, List<TrackerEntry> courses});

(String, List<String>) trackerExport(List<TrackerSemester> semesters) {
  final gradeOnly = <String>[];
  var version = 2;
  var retaken = false;
  final written = <Map<String, dynamic>>[];
  for (final semester in semesters) {
    final courses = <Map<String, dynamic>>[];
    for (final entry in semester.courses) {
      final (components, bestOf, fits) = _components(entry.marks);
      final quick = entry.quick || !fits;
      if (!entry.quick && !fits) gradeOnly.add(entry.code);
      final target = entry.target != kDefaultTarget ? entry.target : null;
      retaken = retaken || entry.retaken;
      if (bestOf.isNotEmpty ||
          target != null ||
          components.any((item) => item.containsKey('group'))) {
        version = kTrackerVersion;
      }
      final bonus =
          entry.marks?.parts
              .where((part) => part.isBonus)
              .fold(0.0, (sum, part) => sum + part.earned()) ??
          0;
      final points = entry.points;
      courses.add({
        'name': '${entry.code} ${entry.title}'.trim(),
        'credits': entry.credits,
        'components': components,
        'manualCGPA': quick && points != null ? _plain(points) : '',
        'bonusMarks': _plain(bonus),
        'mode': quick ? 'quick' : 'detailed',
        if (entry.retaken) 'retaken': true,
        if (bestOf.isNotEmpty) 'bestOf': bestOf,
        'target': ?target,
      });
    }
    written.add({'name': semester.name, 'courses': courses});
  }
  if (retaken && version < 3) version = 3;
  final content = const JsonEncoder.withIndent(
    '  ',
  ).convert({'version': version, 'semesters': written});
  return (content, gradeOnly);
}

(List<Map<String, dynamic>>, Map<String, dynamic>, bool) _components(
  CourseMarks? marks,
) {
  final parts = [
    for (final part in marks?.parts ?? const <MarkPart>[])
      if (!part.isBonus) part,
  ];
  bool isShort(double value) =>
      (value * 10000 - (value * 10000).roundToDouble()).abs() < 1e-7;
  final owners = <MarkPart, String>{};
  final claimed = <String>{};
  String? claim(MarkPart part) {
    final group = [
      inferGroup(part.name),
      ..._spareGroups,
    ].where((group) => !claimed.contains(group)).firstOrNull;
    if (group != null) {
      claimed.add(group);
      owners[part] = group;
    }
    return group;
  }

  var fits = true;
  for (final part in parts) {
    if (part.counted >= part.scores.length) continue;
    if (part.counted > _bestLimit || claim(part) == null) fits = false;
  }
  for (final part in parts) {
    final count = part.scores.length;
    if (owners.containsKey(part) ||
        count < 2 ||
        part.counted < count ||
        count > _bestLimit ||
        isShort(part.weight / count) ||
        claimed.contains(inferGroup(part.name))) {
      continue;
    }
    claim(part);
  }

  final components = <Map<String, dynamic>>[];
  final bestOf = <String, dynamic>{};
  for (final part in parts) {
    final owner = owners[part];
    final count = part.scores.length;
    if (owner != null) {
      bestOf[owner] = {'count': part.counted, 'weight': _plain(part.weight)};
    }
    for (var i = 0; i < (count == 0 ? 1 : count); i++) {
      final name = count > 1 ? '${part.name} ${i + 1}' : part.name;
      final score = count == 0 ? null : part.scores[i];
      final inferred = inferGroup(name);
      final group =
          owner ??
          [
            inferred,
            ..._spareGroups,
          ].where((group) => !claimed.contains(group)).firstOrNull;
      if (group == null) fits = false;
      final outOf = score?.outOf ?? part.weight;
      final got = score == null || score.isPending ? null : score.got;
      components.add({
        'name': name,
        'score': got == null ? '' : _plain(got > outOf ? outOf : got),
        'outOf': outOf > 0 ? _plain(outOf) : '',
        'weight': owner != null
            ? ''
            : _plain(part.weight / (count == 0 ? 1 : count)),
        if (group != null && group != inferred) 'group': group,
      });
    }
  }
  return (components, bestOf, fits);
}
