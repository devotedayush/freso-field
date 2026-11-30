/// Convert Devanagari digits without changing punctuation or units.
String decimalDigits(String value) => value.replaceAllMapped(
  RegExp('[०-९]'),
  (m) => (m[0]!.codeUnitAt(0) - 0x0966).toString(),
);
