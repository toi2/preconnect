import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preconnect/pages/shared_widgets/code_share.dart';

class JsonFiles {
  const JsonFiles();

  Future<void> share(BuildContext context, String content, String name) =>
      shareCodeFile(
        context,
        code: content,
        fileName: name,
        subject: 'Grade Tracker File',
      );

  Future<XFile?> pick() => openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Marks File',
        extensions: ['json'],
        mimeTypes: ['application/json'],
        uniformTypeIdentifiers: ['public.json'],
      ),
    ],
  );
}
