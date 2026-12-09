import 'package:flutter/services.dart';

/// Formats a Naira amount with thousands separators, the same way the
/// website does (e.g. 11505.5 -> "11,505.50"). Accepts num, String, or
/// null (num?/dynamic) since API values arrive in different shapes.
String nairaAmount(dynamic value) {
  final n = value is num ? value.toDouble() : (double.tryParse('$value') ?? 0);
  final fixed = n.toStringAsFixed(2);
  final parts = fixed.split('.');
  final whole = parts[0];
  final isNegative = whole.startsWith('-');
  final digits = isNegative ? whole.substring(1) : whole;

  final buf = StringBuffer();
  for (int i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return '${isNegative ? '-' : ''}$buf.${parts[1]}';
}


/// "1,250.50" or "1250" -> 1250.5. Use this for every amount the customer types, so the thousands commas never break a number.
double parseAmount(String text) => double.tryParse(text.replaceAll(',', '').trim()) ?? 0;

/// Shows an amount box with thousands commas while the customer types: 1000 -> 1,000, 20000 -> 20,000.
class ThousandsInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final t = newValue.text.replaceAll(RegExp(r'[^0-9.]'), '');
    final dot = t.indexOf('.');
    var whole = dot == -1 ? t : t.substring(0, dot);
    var frac = dot == -1 ? '' : '.${t.substring(dot + 1).replaceAll('.', '')}';
    if (frac.length > 3) frac = frac.substring(0, 3); // at most 2 decimals
    whole = whole.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final b = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) b.write(',');
      b.write(whole[i]);
    }
    final out = b.toString() + frac;
    return TextEditingValue(text: out, selection: TextSelection.collapsed(offset: out.length));
  }
}
