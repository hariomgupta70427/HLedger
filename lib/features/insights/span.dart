/// The stretch of time a breakdown covers.
enum Span {
  month('This month', 'this month'),
  lastMonth('Last month', 'last month'),
  all('All time', 'in total');

  const Span(this.label, this.phrase);

  final String label;
  final String phrase;

  bool covers(DateTime at, DateTime now) {
    if (this == all) return true;
    final month = this == Span.month
        ? DateTime(now.year, now.month)
        : DateTime(now.year, now.month - 1);
    return at.year == month.year && at.month == month.month;
  }
}
