import 'package:flutter/material.dart';

String timeLabel(int seconds, {bool date = false}) {
  final time = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  final now = DateTime.now();
  final clock =
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  return !date && DateUtils.isSameDay(time, now)
      ? clock
      : '${time.month} 月 ${time.day} 日  $clock';
}
