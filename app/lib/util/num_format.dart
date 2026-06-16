// Format a frequency for display: keep meaningful decimals (so 7.83 stays
// "7.83") but trim trailing zeros (so 10.0 -> "10", 7.50 -> "7.5").
String fmtHz(double v) {
  final s = v.toStringAsFixed(2);
  if (s.endsWith('00')) return v.toStringAsFixed(0); // 10.00 -> "10"
  if (s.endsWith('0')) return v.toStringAsFixed(1);  // 7.50 -> "7.5"
  return s;                                          // 7.83 -> "7.83"
}
