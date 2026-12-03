class CrashSourceLocation {
  const CrashSourceLocation({
    required this.file,
    required this.function,
    required this.line,
    required this.column,
  });

  final String file;
  final String function;
  final int line;
  final int column;
}

class CrashSourceLocationParser {
  const CrashSourceLocationParser._();

  static final RegExp _applicationFrame = RegExp(
    r'^\s*#\d+\s+(.+?)\s+\(package:my123/([A-Za-z0-9_./%-]+\.dart):(\d+):(\d+)\)\s*$',
  );

  static CrashSourceLocation? parse(String? sanitizedStackTrace) {
    if (sanitizedStackTrace == null || sanitizedStackTrace.trim().isEmpty) {
      return null;
    }

    for (final rawLine in sanitizedStackTrace.split('\n')) {
      final lineText = rawLine.trim();
      if (lineText.isEmpty || lineText == '<asynchronous suspension>') {
        continue;
      }

      final match = _applicationFrame.firstMatch(lineText);
      if (match == null) continue;

      final function = match.group(1)?.trim() ?? '';
      final relativeFile = match.group(2)?.trim() ?? '';
      final line = int.tryParse(match.group(3) ?? '');
      final column = int.tryParse(match.group(4) ?? '');
      if (function.isEmpty ||
          relativeFile.isEmpty ||
          relativeFile.split('/').contains('..') ||
          line == null ||
          line < 1 ||
          column == null ||
          column < 1) {
        continue;
      }

      return CrashSourceLocation(
        file: 'lib/$relativeFile',
        function: function,
        line: line,
        column: column,
      );
    }

    return null;
  }
}
