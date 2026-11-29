import 'package:flutter/material.dart';

enum MitraAvailabilityStatus {
  available,
  resting,
  outsideHours,
  closedToday,
}

class MitraAvailabilityResult {
  final MitraAvailabilityStatus status;
  final String? todayHoursLabel;

  const MitraAvailabilityResult({
    required this.status,
    this.todayHoursLabel,
  });

  bool get isAvailable => status == MitraAvailabilityStatus.available;

  String badgeLabel(bool isIndo) {
    switch (status) {
      case MitraAvailabilityStatus.available:
        return isIndo ? 'Tersedia' : 'Available';
      case MitraAvailabilityStatus.resting:
        return isIndo ? 'Istirahat' : 'Resting';
      case MitraAvailabilityStatus.outsideHours:
        return isIndo ? 'Di Luar Jam Kerja' : 'Outside Hours';
      case MitraAvailabilityStatus.closedToday:
        return isIndo ? 'Tutup Hari Ini' : 'Closed Today';
    }
  }

  String detailMessage(bool isIndo) {
    switch (status) {
      case MitraAvailabilityStatus.available:
        return todayHoursLabel != null
            ? (isIndo
                ? 'Mitra siap menerima pesanan (Jam kerja hari ini: $todayHoursLabel).'
                : 'Partner is ready for orders (Today: $todayHoursLabel).')
            : (isIndo
                ? 'Mitra siap menerima pesanan.'
                : 'Partner is ready for orders.');
      case MitraAvailabilityStatus.resting:
        return isIndo
            ? 'Mitra sedang mengaktifkan Mode Istirahat dan belum menerima pesanan langsung saat ini.'
            : 'Partner is currently on Resting Mode and not taking immediate orders.';
      case MitraAvailabilityStatus.outsideHours:
        return todayHoursLabel != null
            ? (isIndo
                ? 'Saat ini di luar jam kerja mitra ($todayHoursLabel).'
                : 'Currently outside partner working hours ($todayHoursLabel).')
            : (isIndo
                ? 'Saat ini di luar jam kerja mitra.'
                : 'Currently outside partner working hours.');
      case MitraAvailabilityStatus.closedToday:
        return isIndo
            ? 'Mitra tidak beroperasi pada hari ini sesuai jadwal kerjanya.'
            : 'Partner is closed on this day per their work schedule.';
    }
  }
}

class MitraAvailabilityEvaluator {
  static const int defaultStartMinutes = 8 * 60; // 08:00
  static const int defaultEndMinutes = 19 * 60; // 19:00

  static int? parseTimeMinutes(dynamic raw) {
    if (raw == null) return null;
    final parts = raw.toString().trim().split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return h * 60 + m;
  }

  static String formatMinutes(int minutes) {
    final h = (minutes ~/ 60).toString().padLeft(2, '0');
    final m = (minutes % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  static MitraAvailabilityResult evaluate({
    required bool isOnline,
    required List<Map<String, dynamic>> schedules,
    DateTime? at,
    bool checkOnlineStatus = true,
    bool checkWorkingHours = true,
  }) {
    final target = (at ?? DateTime.now()).toLocal();
    final targetMinutes = target.hour * 60 + target.minute;

    int? startMin;
    int? endMin;
    String? hoursLabel;

    if (schedules.isEmpty) {
      // Fallback jadwal standar dari Ketok (08:00 - 19:00) jika belum ada row jadwal
      startMin = defaultStartMinutes;
      endMin = defaultEndMinutes;
      hoursLabel = '08:00 - 19:00';
    } else {
      Map<String, dynamic>? dayRow;
      for (final row in schedules) {
        if (row['hari'] == target.weekday) {
          dayRow = row;
          break;
        }
      }

      if (dayRow == null || dayRow['aktif'] != true) {
        if (checkOnlineStatus && !isOnline) {
          return const MitraAvailabilityResult(
            status: MitraAvailabilityStatus.resting,
          );
        }
        return const MitraAvailabilityResult(
          status: MitraAvailabilityStatus.closedToday,
        );
      }

      startMin = parseTimeMinutes(dayRow['jam_mulai']) ?? defaultStartMinutes;
      endMin = parseTimeMinutes(dayRow['jam_selesai']) ?? defaultEndMinutes;
      hoursLabel = '${formatMinutes(startMin)} - ${formatMinutes(endMin)}';
    }

    if (checkOnlineStatus && !isOnline) {
      return MitraAvailabilityResult(
        status: MitraAvailabilityStatus.resting,
        todayHoursLabel: hoursLabel,
      );
    }

    if (checkWorkingHours && (targetMinutes < startMin || targetMinutes >= endMin)) {
      return MitraAvailabilityResult(
        status: MitraAvailabilityStatus.outsideHours,
        todayHoursLabel: hoursLabel,
      );
    }

    return MitraAvailabilityResult(
      status: MitraAvailabilityStatus.available,
      todayHoursLabel: hoursLabel,
    );
  }
}

/// Filter matriks abu-abu untuk thumbnail layanan yang sedang tidak tersedia.
const ColorFilter ketokGreyscaleColorFilter = ColorFilter.matrix(<double>[
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 0.65, 0,
]);
