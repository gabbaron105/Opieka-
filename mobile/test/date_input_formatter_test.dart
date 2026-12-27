import 'package:family_care/date_input_formatter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

TextEditingValue at(String text, [int? cursor]) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: cursor ?? text.length),
);

void main() {
  final formatter = PolishDateInputFormatter();

  String type(String keys) {
    var value = TextEditingValue.empty;
    for (final key in keys.split('')) {
      value = formatter.formatEditUpdate(value, at(value.text + key));
    }
    return value.text;
  }

  test('dots appear while typing digits', () {
    expect(type('01'), '01.');
    expect(type('0105'), '01.05.');
    expect(type('01051948'), '01.05.1948');
    expect(type('010519487'), '01.05.1948');
  });

  test('typing the dots by hand also works', () {
    expect(type('01.05.1948'), '01.05.1948');
    expect(type('1.5.1948'), '01.05.1948');
  });

  test('a shorter date can replace the old one', () {
    final value = formatter.formatEditUpdate(at('31.02.1948'), at('1.5.1948'));
    expect(value.text, '01.05.1948');
  });

  test('Backspace can clear the whole field', () {
    var value = at('01.05.1948');
    for (var i = 0; i < 20 && value.text.isNotEmpty; i++) {
      value = formatter.formatEditUpdate(
        value,
        at(value.text.substring(0, value.text.length - 1)),
      );
    }
    expect(value.text, isEmpty);
  });

  test('editing in the middle keeps the cursor there', () {
    // 01.05.1948 -> the second digit removed
    final value = formatter.formatEditUpdate(
      at('01.05.1948', 2),
      at('0.05.1948', 1),
    );
    expect(value.selection.end, 1);
  });
}
