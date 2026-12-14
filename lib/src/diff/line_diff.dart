/// A unified-style diff of [after] against [before], or an empty string when
/// they are equal. A `null` [before] means the file does not exist yet.
///
/// The whole file is shown with context markers rather than hunks: generated
/// enum files are small, so a longest-common-subsequence over lines is cheap.
String unifiedDiff({
  required String path,
  required String? before,
  required String after,
}) {
  if (before == after) return '';
  final oldLines = before == null ? const <String>[] : _lines(before);
  final newLines = _lines(after);

  // lengths[i][j]: LCS length of oldLines[i..] and newLines[j..].
  final lengths = List.generate(
    oldLines.length + 1,
    (_) => List.filled(newLines.length + 1, 0),
  );
  for (var i = oldLines.length - 1; i >= 0; i--) {
    for (var j = newLines.length - 1; j >= 0; j--) {
      lengths[i][j] = oldLines[i] == newLines[j]
          ? lengths[i + 1][j + 1] + 1
          : (lengths[i + 1][j] >= lengths[i][j + 1]
                ? lengths[i + 1][j]
                : lengths[i][j + 1]);
    }
  }

  final buffer = StringBuffer()
    ..writeln(before == null ? '--- /dev/null' : '--- $path')
    ..writeln('+++ $path');
  var i = 0;
  var j = 0;
  while (i < oldLines.length && j < newLines.length) {
    if (oldLines[i] == newLines[j]) {
      buffer.writeln(' ${oldLines[i]}');
      i++;
      j++;
    } else if (lengths[i + 1][j] >= lengths[i][j + 1]) {
      buffer.writeln('-${oldLines[i++]}');
    } else {
      buffer.writeln('+${newLines[j++]}');
    }
  }
  while (i < oldLines.length) {
    buffer.writeln('-${oldLines[i++]}');
  }
  while (j < newLines.length) {
    buffer.writeln('+${newLines[j++]}');
  }
  return buffer.toString();
}

List<String> _lines(String text) {
  final lines = text.split('\n');
  // A trailing newline is not an extra empty line.
  if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
  return lines;
}
