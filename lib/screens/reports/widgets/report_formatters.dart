class ReportFormatters {
  static String money(num value) {
    final negative = value < 0;
    final absolute = value.abs();
    final hasDecimals = absolute % 1 != 0;
    final rawAmount = hasDecimals
        ? absolute.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')
        : absolute.round().toString();
    final parts = rawAmount.split('.');
    final amount = parts.first;
    final buffer = StringBuffer();

    if (amount.length <= 3) {
      buffer.write(amount);
    } else {
      final lastThree = amount.substring(amount.length - 3);
      var leading = amount.substring(0, amount.length - 3);
      while (leading.length > 2) {
        buffer.write('${leading.substring(0, leading.length - 2)},');
        leading = leading.substring(leading.length - 2);
      }
      buffer.write('$leading,$lastThree');
    }

    final decimal = parts.length > 1 ? '.${parts.last}' : '';
    return '${negative ? '-' : ''}\u20B9${buffer.toString()}$decimal';
  }

  static String number(num value) {
    return value.round().toString();
  }
}
