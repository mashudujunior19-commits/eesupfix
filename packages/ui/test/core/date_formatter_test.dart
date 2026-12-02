import 'package:flutter_test/flutter_test.dart';
import 'package:ui/src/core/utils/date_formatter.dart';

void main() {
  test('a database (UTC) time is shown in the phone\'s local time', () {
    final utc = DateTime.utc(2026, 12, 1, 18, 13);
    final local = utc.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    expect(DateFormatter.formatTime(utc), '$hh:$mm');
  });

  test('the track timeline never shows "20:13 PM"', () {
    final text = DateFormatter.yetAnotherDateFormat2(DateTime(2026, 12, 1, 20, 13));
    expect(text, '2026-12-01 20:13');
  });
}
