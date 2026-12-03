DateTime trustedUtcDate(DateTime trustedNowUtc) {
  final utc = trustedNowUtc.toUtc();
  return DateTime.utc(utc.year, utc.month, utc.day);
}

DateTime dueDateAsUtcDate(DateTime dueDate) {
  return DateTime.utc(dueDate.year, dueDate.month, dueDate.day);
}

bool isDueAt({
  required DateTime dueDate,
  required DateTime trustedNowUtc,
}) {
  return !dueDateAsUtcDate(dueDate).isAfter(trustedUtcDate(trustedNowUtc));
}

int overdueDaysAt({
  required DateTime dueDate,
  required DateTime trustedNowUtc,
}) {
  final days =
      trustedUtcDate(trustedNowUtc).difference(dueDateAsUtcDate(dueDate)).inDays;
  return days < 0 ? 0 : days;
}

int daysUntilDueAt({
  required DateTime dueDate,
  required DateTime trustedNowUtc,
}) {
  return dueDateAsUtcDate(dueDate)
      .difference(trustedUtcDate(trustedNowUtc))
      .inDays;
}
