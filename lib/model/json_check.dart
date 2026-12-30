const int kImportFileLimit = 1024 * 1024;

class FileException implements Exception {
  const FileException(this.message);

  final String message;

  @override
  String toString() => message;
}

void checkFileSize(int length) {
  if (length > kImportFileLimit) {
    throw const FileException('This file is too large to import.');
  }
}
