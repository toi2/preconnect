import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/api/app_content.dart';
import 'package:preconnect/model/progress_info.dart';
import 'package:preconnect/model/section_info.dart';
import 'package:preconnect/pages/cgpa_calculator.dart';
import 'package:preconnect/pages/ui_kit.dart';
import 'package:preconnect/pages/shared_widgets/json_files.dart';
import 'package:preconnect/tools/app_navigator.dart';
import 'package:preconnect/tools/app_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'cgpa_calc_data_default';

class _Files extends JsonFiles {
  String? content;
  String? name;
  XFile? next;
  bool fails = false;

  @override
  Future<void> share(BuildContext context, String content, String name) async {
    if (fails) throw const FileSystemException('full');
    this.content = content;
    this.name = name;
  }

  @override
  Future<XFile?> pick() async {
    if (fails) throw const FileSystemException('denied');
    return next;
  }

  void offer(String text) => next = XFile.fromData(utf8.encode(text));
}

Section _section(String code, {int session = 7}) => Section.fromJson({
  'sectionId': code.hashCode,
  'courseCode': code,
  'name': '$code Title',
  'sectionName': '1',
  'semesterSessionId': session,
  'courseCredit': 3,
  'sectionSchedule': <String, dynamic>{'classSchedules': <dynamic>[]},
});

Widget _page(_Files files, List<Section> sections, double textScale) =>
    MaterialApp(
      key: UniqueKey(),
      navigatorKey: AppNavigator.key,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: CgpaCalculatorPage(
        info: ProgressInfo(
          programName: 'CSE',
          totalCredit: 136,
          headers: const [],
          completedCourses: const [],
          majorOptions: const [],
          minorOptions: const [],
          curriculumCourses: const [],
        ),
        currentSections: sections,
        currentCgpa: '',
        suggested: const [],
        onRefresh: () async => null,
        jsonFiles: files,
      ),
    );

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 30)),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppContent.loadBundled);

  Future<void> show(
    WidgetTester tester,
    _Files files, {
    int session = 7,
    Size size = const Size(430, 3200),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      _page(files, [_section('CSE320', session: session)], textScale),
    );
    await _settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await _settle(tester);
  }

  Future<void> expire(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await _settle(tester);
  }

  Future<void> enterFinal(WidgetTester tester, String mark) async {
    await tap(tester, find.text('CSE320').first);
    await tester.enterText(find.byType(TextField).at(12), mark);
    await _settle(tester);
    Navigator.of(tester.element(find.byType(AppSegments<bool>))).pop();
    await _settle(tester);
  }

  String badge(WidgetTester tester) =>
      tester.widget<SectionBadge>(find.byType(SectionBadge).first).label;

  String? stored() => AppStorage.instance.getStringSync(_key);

  Future<void> trackerImport(WidgetTester tester) async {
    final files = _Files();
    final tracker = File('test/fixtures/tracker_file.json').readAsStringSync();
    await show(tester, files);
    await enterFinal(tester, '24');
    final saved = stored();

    for (final (text, message) in [
      ('{"semesters": 3}', 'This is not a Grade Tracker file.'),
      (
        '{"version":4,"semesters":[]}',
        'No course in this file matches your current courses.',
      ),
    ]) {
      files.offer(text);
      await tap(tester, find.text('Import Marks'));
      expect(find.byType(Dialog), findsNothing);
      expect(find.text(message), findsOneWidget);
      expect(stored(), saved);
      await expire(tester);
    }

    files.offer(tracker);
    await tap(tester, find.text('Import Marks'));
    expect(
      find.textContaining('REPLACES what you have for: CSE320.'),
      findsOneWidget,
    );
    await tap(tester, find.text('Cancel'));
    expect(stored(), saved);

    await tap(tester, find.text('Import Marks'));
    await tester.tap(
      find.descendant(of: find.byType(Dialog), matching: find.text('Import')),
    );
    await _settle(tester);
    await _settle(tester);
    expect(find.text('Imported marks for 1 course.'), findsOneWidget);
    expect(badge(tester), 'B+');
    final course =
        (jsonDecode(stored()!) as Map)['courseMarks']['CSE320'] as Map;
    expect(course['target'], 'B+');
    expect(course['own'], true);
    expect(course['parts'], hasLength(6));
    await expire(tester);

    await show(tester, files);
    expect(badge(tester), 'B+');
    expect(find.text('For a B+: about 70% in the rest'), findsNothing);
    expect(find.text('On track for B+'), findsOneWidget);
  }

  Future<void> trackerExports(WidgetTester tester) async {
    final files = _Files();
    await show(tester, files);
    await enterFinal(tester, '24');
    await tap(tester, find.text('Export for Grade Tracker'));
    expect(files.name, 'semester-data.json');
    final json = jsonDecode(files.content!) as Map<String, dynamic>;
    final semester = (json['semesters'] as List).single as Map;
    expect(semester['name'], 'Current semester');
    final course = (semester['courses'] as List).single as Map;
    expect(course['name'], 'CSE320 CSE320 Title');
    expect(course['mode'], 'detailed');
    expect(files.content, isNot(contains('studentId')));
    await expire(tester);

    await show(tester, files, session: 20263);
    await tap(tester, find.text('Export for Grade Tracker'));
    final named = jsonDecode(files.content!) as Map<String, dynamic>;
    expect((named['semesters'] as List).single['name'], 'Fall 2026');
    await expire(tester);
  }

  Future<void> failures(WidgetTester tester) async {
    final files = _Files();
    await show(tester, files);
    await enterFinal(tester, '24');
    final saved = stored();

    await tap(tester, find.text('Import Marks'));
    expect(find.byType(Dialog), findsNothing);

    for (final (text, message) in [
      ('{oops', 'This is not a Grade Tracker file.'),
      (' ' * (1024 * 1024 + 1), 'This file is too large to import.'),
    ]) {
      files.offer(text);
      await tap(tester, find.text('Import Marks'));
      expect(find.byType(Dialog), findsNothing);
      expect(find.text(message), findsOneWidget);
      expect(stored(), saved);
      await expire(tester);
    }

    files.fails = true;
    await tap(tester, find.text('Import Marks'));
    expect(find.text('Could not read the file.'), findsOneWidget);
    await expire(tester);
    await tap(tester, find.text('Export for Grade Tracker'));
    expect(find.text('Could not export your courses.'), findsOneWidget);
    expect(stored(), saved);
    await expire(tester);
  }

  Future<void> narrowPhone(WidgetTester tester) async {
    final files = _Files();
    final report = FlutterError.onError!;
    final overflows = <String>[];
    FlutterError.onError = (details) {
      final text = details.toString();
      if (!text.contains('overflowed')) return report(details);
      if (!text.contains('ui_chrome.dart')) overflows.add(text);
    };
    try {
      await show(tester, files, size: const Size(320, 640), textScale: 2);
      await tester.scrollUntilVisible(
        find.text('Export for Grade Tracker'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await _settle(tester);
    } finally {
      FlutterError.onError = report;
    }
    expect(overflows, isEmpty);
    final card = tester.getRect(
      find.ancestor(
        of: find.text('Import Marks'),
        matching: find.byType(AppCard),
      ),
    );
    expect(card.right, lessThanOrEqualTo(320));
    for (final label in ['Import Marks', 'Export for Grade Tracker']) {
      final button = tester.getRect(
        find.widgetWithText(AppActionButton, label),
      );
      final text = tester.getRect(find.text(label));
      expect(card.expandToInclude(button), card);
      expect(button.expandToInclude(text), button);
    }
    await tap(tester, find.byTooltip('Help').last);
    await tester.scrollUntilVisible(
      find.text('Another Account'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await _settle(tester);
    expect(find.text('Another Account'), findsOneWidget);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.text('Another Account'))).pop();
    await _settle(tester);
  }

  testWidgets(
    'the tracker file imports, exports and fails without changing anything',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('preconnect_tracker_'),
      ))!;
      addTearDown(() => directory.delete(recursive: true));
      for (final scenario in [
        trackerImport,
        trackerExports,
        failures,
        narrowPhone,
      ]) {
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(
          () => AppStorage.initialize(cacheDirectory: directory),
        );
        await scenario(tester);
        await tester.pump(const Duration(seconds: 5));
        await _settle(tester);
      }
    },
  );
}
