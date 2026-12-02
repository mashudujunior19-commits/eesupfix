import 'package:intl/intl.dart';

class DateFormatter {
  /// Database times arrive in UTC. Show them in the phone's own (South African)
  /// time, otherwise "Placed" reads two hours early (BUG-029).
  static DateTime _local(DateTime date) => date.isUtc ? date.toLocal() : date;

  static String formatTime(DateTime date) {
    String formattedDate = DateFormat('HH:mm', 'en_US').format(_local(date));
    return formattedDate;
  }

  static String yetAnotherDateFormat(DateTime date) {
    String formattedDate = DateFormat('yyy-MM-dd', 'en_US').format(_local(date));
    return formattedDate;
  }

  static String yetAnotherDateFormat2(DateTime date) {
    String formattedDate =
        DateFormat('yyy-MM-dd HH:mm', 'en_US').format(_local(date));
    return formattedDate;
  }

  static String formatDate(DateTime date) {
    return DateFormat('yyy-MM-dd', 'en_US').format(_local(date));
  }

  static String formatDateAndTime(DateTime date) {
    return DateFormat.yMMMMEEEEd().add_jm().format(_local(date));
  }

  static String formatDateToNameday(DateTime date) {
    return DateFormat.yMMMMEEEEd().format(_local(date));
  }

  static String formatDateToNamedayWithTime(DateTime date) {
    //with 24 hour format
    //wit PM or AM
    return '${DateFormat.yMMMMEEEEd().format(_local(date))} at ${formatTime(date)}';
  }

  static String formatDateToNamedayWithTime3(DateTime date) {
    //with 24 hour format
    //wit PM or AM
    return DateFormat.yMMMMd().format(_local(date));
  }

  static String formatDateToNamedayWithTime2(DateTime date) {
    //with 24 hour format
    //wit PM or AM
    return DateFormat.yMMMEd().add_jm().format(_local(date));
  }

//get a string like 18 Dec from a date
  String formatDateToDayMonth(DateTime date) {
    String formattedDate = DateFormat('dd MMM').format(_local(date));
    return formattedDate;
  }
}
