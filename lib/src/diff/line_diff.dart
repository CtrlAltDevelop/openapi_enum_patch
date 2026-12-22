import 'dart:typed_data';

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

  // deletes[i * m + j]: whether the walk drops oldLines[i] rather than adding
  // newLines[j]. One byte per cell; the LCS lengths need only two rows.
  final m = newLines.length;
  final deletes = Uint8List(oldLines.length * m);
  var below = Int32List(m + 1);
  var row = Int32List(m + 1);
  for (var i = oldLines.length - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      final delete = below[j] >= row[j + 1];
      if (delete) deletes[i * m + j] = 1;
      row[j] = oldLines[i] == newLines[j]
          ? below[j + 1] + 1
          : (delete ? below[j] : row[j + 1]);
    }
    (below, row) = (row, below);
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
    } else if (deletes[i * m + j] == 1) {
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
