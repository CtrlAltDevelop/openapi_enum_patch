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

  // Lines shared at both ends need no table, which is most of a typical edit.
  var head = 0;
  while (head < oldLines.length &&
      head < newLines.length &&
      oldLines[head] == newLines[head]) {
    head++;
  }
  var tail = 0;
  while (tail < oldLines.length - head &&
      tail < newLines.length - head &&
      oldLines[oldLines.length - 1 - tail] ==
          newLines[newLines.length - 1 - tail]) {
    tail++;
  }
  final oldMiddle = oldLines.sublist(head, oldLines.length - tail);
  final newMiddle = newLines.sublist(head, newLines.length - tail);

  // deletes[i * m + j]: whether the walk drops oldLines[i] rather than adding
  // newLines[j]. One byte per cell; the LCS lengths need only two rows.
  final m = newMiddle.length;
  final deletes = Uint8List(oldMiddle.length * m);
  var below = Int32List(m + 1);
  var row = Int32List(m + 1);
  for (var i = oldMiddle.length - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      final delete = below[j] >= row[j + 1];
      if (delete) deletes[i * m + j] = 1;
      row[j] = oldMiddle[i] == newMiddle[j]
          ? below[j + 1] + 1
          : (delete ? below[j] : row[j + 1]);
    }
    (below, row) = (row, below);
  }

  final buffer = StringBuffer()
    ..writeln(before == null ? '--- /dev/null' : '--- $path')
    ..writeln('+++ $path');
  for (final line in oldLines.take(head)) {
    buffer.writeln(' $line');
  }
  var i = 0;
  var j = 0;
  while (i < oldMiddle.length && j < newMiddle.length) {
    if (oldMiddle[i] == newMiddle[j]) {
      buffer.writeln(' ${oldMiddle[i]}');
      i++;
      j++;
    } else if (deletes[i * m + j] == 1) {
      buffer.writeln('-${oldMiddle[i++]}');
    } else {
      buffer.writeln('+${newMiddle[j++]}');
    }
  }
  while (i < oldMiddle.length) {
    buffer.writeln('-${oldMiddle[i++]}');
  }
  while (j < newMiddle.length) {
    buffer.writeln('+${newMiddle[j++]}');
  }
  for (final line in oldLines.skip(oldLines.length - tail)) {
    buffer.writeln(' $line');
  }
  return buffer.toString();
}

List<String> _lines(String text) {
  final lines = text.split('\n');
  // A trailing newline is not an extra empty line.
  if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
  return lines;
}
