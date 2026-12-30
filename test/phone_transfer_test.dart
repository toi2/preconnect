import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/cgpa_calculator.dart';
import 'package:preconnect/pages/shared_widgets/json_files.dart';
import 'package:preconnect/tools/app_navigator.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:preconnect/tools/storage_keys.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/cipher.dart';

class _Files extends JsonFiles {
  String? content;

  @override
  Future<void> share(BuildContext context, String content, String name) async =>
      this.content = content;

  @override
  Future<XFile?> pick() async => XFile.fromData(utf8.encode(content!));
}

CompletedCourse _completed(String code, String grade, double point) =>
    CompletedCourse(
      code: code,
      title: '$code Title',
      credit: 3,
      grade: grade,
      gradePoint: point,
      semesterSession: 'Spring 2026',
      isCompleted: true,
    );

Map<String, dynamic> _score(num? got, num outOf) => {
  'got': ?got,
  'outOf': outOf,
};

Map<String, dynamic> _part(
  String name,
  num weight,
  List<Map<String, dynamic>> scores, [
  int? best,
]) => {'name': name, 'weight': weight, 'best': ?best, 'scores': scores};

Map<String, dynamic> _course(
  List<Map<String, dynamic>> parts, {
  bool picked = false,
  String? target,
}) => {
  'session': 7,
  'picked': picked,
  'own': true,
  'target': ?target,
  'parts': parts,
};

final Map<String, dynamic> _typed = {
  'currentGrades': {'CSE320': 'B', 'XYZ201': 'B+', 'XYZ202': 'C+'},
  'courseMarks': {
    'CSE320': _course([
      _part('Quiz', 20, [
        _score(9, 10),
        _score(6.5, 10),
        _score(7, 10),
        _score(null, 10),
      ], 2),
      _part('Mid', 30, [_score(21, 30)]),
      _part('Final', 50, [_score(null, 50)]),
      _part('Bonus', 2, [_score(2, 2)]),
    ], target: 'A-'),
    'XYZ201': _course([
      _part('Assignment', 40, [_score(16, 20), _score(17, 20)]),
      _part('Project', 60, [_score(48, 60)]),
    ]),
  },
  'currentTerm': 2,
  'plannedTerms': [3, 4],
  'plannedCourses': [
    {
      'term': 3,
      'code': 'XYZ301',
      'title': 'Sample Methods',
      'credit': '3',
      'grade': 'A-',
    },
  ],
  'retakeGrades': {'XYZ101': 'A'},
  'targetCgpa': 3.6,
};

void _signIn(String account) {
  String part(Object value) => base64Url.encode(utf8.encode(jsonEncode(value)));
  FlutterSecureStorage.setMockInitialValues({
    'id_token': '${part({})}.${part({'sub': account})}.${part('x')}',
  });
}

const _codes = ['CSE320', 'XYZ201', 'XYZ202'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppContent.loadBundled);
  setUp(mockCipher);

  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> phone(
    WidgetTester tester,
    _Files files,
    String account, {
    Map<String, dynamic>? typed,
    List<String> codes = _codes,
  }) async {
    tester.view.physicalSize = const Size(700, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await AppStorage.instance.clear();
      await AppStorage.instance.setString(StorageKeys.studentId, account);
      if (typed != null) {
        await AppStorage.instance.setString(
          'cgpa_calc_data_$account',
          jsonEncode(typed),
        );
      }
    });
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        navigatorKey: AppNavigator.key,
        home: CgpaCalculatorPage(
          info: ProgressInfo(
            programName: 'CSE',
            totalCredit: 136,
            headers: const [],
            completedCourses: [
              _completed('XYZ101', 'C', 2),
              _completed('XYZ102', 'B', 3),
            ],
            majorOptions: const [],
            minorOptions: const [],
            curriculumCourses: const [],
          ),
          currentSections: [
            for (final code in codes)
              Section.fromJson({
                'sectionId': code.hashCode,
                'courseCode': code,
                'name': '$code Title',
                'sectionName': '1',
                'semesterSessionId': 7,
                'courseCredit': 3,
                'sectionSchedule': <String, dynamic>{
                  'classSchedules': <dynamic>[],
                },
              }),
          ],
          currentCgpa: '2.50',
          suggested: const [],
          onRefresh: () async => null,
          jsonFiles: files,
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> send(
    WidgetTester tester,
    String button, [
    String? confirm,
  ]) async {
    final finder = find.text(button);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await settle(tester);
    if (confirm == null) return;
    await tester.tap(
      find.descendant(of: find.byType(Dialog), matching: find.text(confirm)),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
    }
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
  }

  List<String> page(WidgetTester tester) => [
    for (final text in tester.widgetList<Text>(find.byType(Text)))
      text.data ?? text.textSpan!.toPlainText(),
  ];

  Map<String, dynamic> stored(String account) =>
      jsonDecode(AppStorage.instance.getStringSync('cgpa_calc_data_$account')!)
          as Map<String, dynamic>;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets('one phone to another keeps every mark, grade and plan', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return call.method == 'Clipboard.getData' ? {'text': copied} : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final files = _Files();

    _signIn('first-account');
    await phone(tester, files, 'first', typed: _typed);
    final before = page(tester);
    final saved = stored('first');
    expect(before, contains('Expected CGPA'));
    await tap(tester, find.byTooltip('Backup'));
    await tap(tester, find.text('Copy Code'));
    final code = copied!;

    await phone(tester, files, 'first');
    expect(page(tester), isNot(before));
    await tap(tester, find.byTooltip('Backup'));
    await tap(tester, find.text('Paste Code'));
    await tap(tester, find.text('Import').last);
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(page(tester), before);
    expect(stored('first'), saved);

    await send(tester, 'Export for Grade Tracker');

    _signIn('second-account');
    await phone(tester, files, 'second');
    copied = code;
    await tap(tester, find.byTooltip('Backup'));
    await tap(tester, find.text('Paste Code'));
    expect(
      find.text('This backup is damaged or from another account.'),
      findsOneWidget,
    );
    Navigator.of(tester.element(find.text('Paste Code'))).pop();
    await settle(tester);

    await send(tester, 'Import Marks', 'Import');
    final marks = stored('second')['courseMarks'] as Map<String, dynamic>;
    expect(marks.keys, unorderedEquals(['CSE320', 'XYZ201']));
    final tracks = before
        .where(RegExp(r'^(On track for|All marks in:) ').hasMatch)
        .toList();
    expect(tracks, hasLength(2));
    for (final line in tracks) {
      expect(page(tester), contains(line));
    }
    expect((marks['CSE320'] as Map)['target'], 'A-');

    await phone(tester, files, 'friend', codes: ['XYZ201', 'XYZ999']);
    await send(tester, 'Import Marks', 'Import');
    expect((stored('friend')['courseMarks'] as Map).keys, ['XYZ201']);
    expect(tester.takeException(), isNull);
  });
}
