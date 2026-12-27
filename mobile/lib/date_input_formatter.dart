import 'package:flutter/services.dart';

/// Turns typed digits into dd.mm.yyyy and adds the dots by itself.
class PolishDateInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    // While deleting, a dot must not come back, or Backspace would get stuck.
    final deleting = _isDeletion(oldValue.text, text);

    var digits = '';
    for (final char in text.split('')) {
      if (RegExp(r'\d').hasMatch(char)) {
        if (digits.length < 8) digits += char;
      } else if (!deleting && (digits.length == 1 || digits.length == 3)) {
        // "1." means "01."
        final last = digits.length - 1;
        digits = '${digits.substring(0, last)}0${digits[last]}';
      }
    }

    final out = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 2 || i == 4) out.write('.');
      out.write(digits[i]);
    }
    if (!deleting && (digits.length == 2 || digits.length == 4)) out.write('.');
    final result = out.toString();

    var cursor = result.length;
    final end = newValue.selection.end;
    if (end >= 0 && end < text.length) {
      final before = text.substring(0, end).replaceAll(RegExp(r'\D'), '');
      final n = before.length;
      cursor = (n + (n > 2 ? 1 : 0) + (n > 4 ? 1 : 0)).clamp(0, result.length);
    }
    return TextEditingValue(
      text: result,
      selection: TextSelection.collapsed(offset: cursor),
    );
  }

  /// True when [after] is [before] with one piece cut out. Replacing the whole
  /// text with a shorter date is not a deletion.
  static bool _isDeletion(String before, String after) {
    if (after.length >= before.length) return false;
    var start = 0;
    while (start < after.length && before[start] == after[start]) {
      start++;
    }
    return before.endsWith(after.substring(start));
  }
}
