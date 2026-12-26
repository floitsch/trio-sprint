// Copyright (C) 2026 Florian Loitsch.

String dayLabel(DateTime day) => [
  day.year.toString().padLeft(4, '0'),
  day.month.toString().padLeft(2, '0'),
  day.day.toString().padLeft(2, '0'),
].join('-');

String dailySeed(DateTime day) => "d1-${dayLabel(day).replaceAll('-', '')}";

String todayDailySeed() => dailySeed(DateTime.now());

const dailyPublicationNotice =
    'Your first ranked finish goes on the public leaderboard under your '
    'nickname or a guest name. Private play uses your first attempt.';

// Store calendar dates in UTC so adding a day is independent of DST.
DateTime? dailySeedDay(String? seed) {
  if (seed == null || !RegExp(r'^d1-[0-9]{8}$').hasMatch(seed)) return null;
  final year = int.parse(seed.substring(3, 7));
  final month = int.parse(seed.substring(7, 9));
  final day = int.parse(seed.substring(9));
  final date = DateTime.utc(year, month, day);
  return year > 0 && dailySeed(date) == seed ? date : null;
}
