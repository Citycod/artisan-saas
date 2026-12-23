/// Parses whole-naira input, including common thousands separators.
/// A dot is a grouping separator only when followed by exactly three digits.
int parseNaira(String raw) {
  final value = raw.trim().replaceFirst(RegExp(r'^₦\s*'), '');
  if (RegExp(r'^\d+$').hasMatch(value)) return int.parse(value);
  for (final separator in [',', '.', ' ']) {
    final escaped = RegExp.escape(separator);
    if (RegExp('^\\d{1,3}($escaped\\d{3})+\$').hasMatch(value)) {
      return int.parse(value.replaceAll(separator, ''));
    }
  }
  throw const FormatException('Enter a whole-naira amount, e.g. 400 000');
}
