import '../../models/fee_model.dart';
import '../../models/student_model.dart';

enum FeeAccountStatus {
  unpaid,
  partiallyPaid,
  paidInFull,
  advancePaid,
  unconfigured,
}

class FeeAccountSummary {
  final int totalPayableMonths;
  final int monthlyFeePaise;
  final int totalPayablePaise;
  final int fullyPaidMonths;
  final int partiallyPaidMonths;
  final int unpaidMonths;
  final int remainingPayableMonths;
  final int partialMonthPaidPaise;
  final int partialMonthRemainingPaise;
  final int advancePaidMonths;
  final int advancePartialPaise;
  final int advanceCreditPaise;
  final int totalReceivedPaise;
  final int outstandingPaise;
  final FeeAccountStatus status;
  final DateTime? nextDueDate;

  const FeeAccountSummary({
    required this.totalPayableMonths,
    required this.monthlyFeePaise,
    required this.totalPayablePaise,
    required this.fullyPaidMonths,
    required this.partiallyPaidMonths,
    required this.unpaidMonths,
    required this.remainingPayableMonths,
    required this.partialMonthPaidPaise,
    required this.partialMonthRemainingPaise,
    required this.advancePaidMonths,
    required this.advancePartialPaise,
    required this.advanceCreditPaise,
    required this.totalReceivedPaise,
    required this.outstandingPaise,
    required this.status,
    this.nextDueDate,
  });

  double get monthlyFee => monthlyFeePaise / 100.0;
  double get totalPayable => totalPayablePaise / 100.0;
  double get totalReceived => totalReceivedPaise / 100.0;
  double get outstanding => outstandingPaise / 100.0;
  double get advanceCredit => advanceCreditPaise / 100.0;
  double get partialMonthRemaining => partialMonthRemainingPaise / 100.0;

  String get statusLabel => switch (status) {
        FeeAccountStatus.paidInFull => 'Paid in Full',
        FeeAccountStatus.partiallyPaid => 'Partially Paid',
        FeeAccountStatus.advancePaid => 'Advance Paid',
        FeeAccountStatus.unpaid => 'Unpaid',
        FeeAccountStatus.unconfigured => 'No Fee Set',
      };
}

class FeeAccounting {
  FeeAccounting._();

  static int toPaise(double amount) => (amount * 100.0 + 1e-9).round();

  static FeeStructureModel? resolveFeeStructure(
    StudentModel student,
    List<FeeStructureModel> structures,
  ) {
    final active = structures.where((s) => s.isActive).toList();
    if (student.batchId != null && student.batchId!.trim().isNotEmpty) {
      final byId = active
          .where((s) => s.batchId.trim() == student.batchId!.trim())
          .firstOrNull;
      if (byId != null) return byId;
    }
    final batchName = student.batch.trim().toLowerCase();
    if (batchName.isNotEmpty) {
      final byName = active
          .where((s) => s.batchName.trim().toLowerCase() == batchName)
          .firstOrNull;
      if (byName != null) return byName;
    }
    return null;
  }

  static DateTime addMonthsClamped(DateTime anchor, int months) {
    final totalMonths = anchor.year * 12 + (anchor.month - 1) + months;
    final targetYear = totalMonths ~/ 12;
    final targetMonth = (totalMonths % 12) + 1;
    final lastDayOfTargetMonth = DateTime(targetYear, targetMonth + 1, 0).day;
    final targetDay =
        anchor.day > lastDayOfTargetMonth ? lastDayOfTargetMonth : anchor.day;
    return DateTime(targetYear, targetMonth, targetDay);
  }

  static int computePayableMonths(DateTime admissionDate, DateTime endDate) {
    final admDate = DateTime(
      admissionDate.year,
      admissionDate.month,
      admissionDate.day,
    );
    final endOnly = DateTime(endDate.year, endDate.month, endDate.day);
    if (!endOnly.isAfter(admDate)) return 1;
    int months = 1;
    while (!addMonthsClamped(admDate, months).isAfter(endOnly)) {
      months++;
    }
    return months;
  }

  static FeeAccountSummary calculate({
    required StudentModel student,
    FeeStructureModel? feeStructure,
    required List<FeePaymentModel> payments,
    DateTime? asOfDate,
  }) {
    final effectiveEnd = student.leftOn ?? asOfDate ?? DateTime.now();

    // Deduplicate verified/completed payments by id and receiptNo
    final seenIds = <String>{};
    final seenReceipts = <String>{};
    int itemizedPaidPaise = 0;
    for (final p in payments) {
      if (p.studentId != student.id) continue;
      if (p.status != FeePaymentStatus.completed &&
          p.status != FeePaymentStatus.success) {
        continue;
      }
      if (p.id.isNotEmpty && !seenIds.add(p.id)) continue;
      final rec = p.receiptNo.trim();
      if (rec.isNotEmpty && !seenReceipts.add(rec)) continue;
      final pPaise = toPaise(p.amount);
      if (pPaise > 0) itemizedPaidPaise += pPaise;
    }

    // Preserve historical unitemized payments if student.feePaid exceeds itemized sum
    final studentPaidPaise = toPaise(student.feePaid);
    final totalReceivedPaise =
        itemizedPaidPaise >= studentPaidPaise ? itemizedPaidPaise : studentPaidPaise;

    // Determine monthly fee & total payable months
    int monthlyFeePaise = 0;
    int totalPayableMonths = 0;
    int totalPayablePaise = 0;

    if (feeStructure != null && feeStructure.isActive && toPaise(feeStructure.amount) > 0) {
      final structPaise = toPaise(feeStructure.amount);
      final freq = feeStructure.frequency.trim().toLowerCase();
      if (freq == 'one-time') {
        totalPayableMonths = 1;
        monthlyFeePaise = structPaise;
        totalPayablePaise = structPaise;
      } else if (freq == 'quarterly') {
        monthlyFeePaise = (structPaise / 3.0).round();
        totalPayableMonths = computePayableMonths(student.admissionDate, effectiveEnd);
        totalPayablePaise = monthlyFeePaise * totalPayableMonths;
      } else if (freq == 'annually' || freq == 'yearly') {
        monthlyFeePaise = (structPaise / 12.0).round();
        totalPayableMonths = computePayableMonths(student.admissionDate, effectiveEnd);
        totalPayablePaise = monthlyFeePaise * totalPayableMonths;
      } else {
        // Default: monthly
        monthlyFeePaise = structPaise;
        totalPayableMonths = computePayableMonths(student.admissionDate, effectiveEnd);
        totalPayablePaise = monthlyFeePaise * totalPayableMonths;
      }
    } else {
      // Fallback for legacy students without a FeeStructure row:
      // Obligation = max(0, student.feeDuePaise) + totalReceivedPaise
      final legacyDuePaise = toPaise(student.feeDue);
      if (legacyDuePaise > 0 || totalReceivedPaise > 0) {
        totalPayableMonths = 1;
        totalPayablePaise = legacyDuePaise + totalReceivedPaise;
        monthlyFeePaise = totalPayablePaise;
      }
    }

    if (totalPayablePaise == 0) {
      if (totalReceivedPaise > 0) {
        return FeeAccountSummary(
          totalPayableMonths: 0,
          monthlyFeePaise: 0,
          totalPayablePaise: 0,
          fullyPaidMonths: 0,
          partiallyPaidMonths: 0,
          unpaidMonths: 0,
          remainingPayableMonths: 0,
          partialMonthPaidPaise: 0,
          partialMonthRemainingPaise: 0,
          advancePaidMonths: 0,
          advancePartialPaise: totalReceivedPaise,
          advanceCreditPaise: totalReceivedPaise,
          totalReceivedPaise: totalReceivedPaise,
          outstandingPaise: 0,
          status: FeeAccountStatus.advancePaid,
        );
      }
      return const FeeAccountSummary(
        totalPayableMonths: 0,
        monthlyFeePaise: 0,
        totalPayablePaise: 0,
        fullyPaidMonths: 0,
        partiallyPaidMonths: 0,
        unpaidMonths: 0,
        remainingPayableMonths: 0,
        partialMonthPaidPaise: 0,
        partialMonthRemainingPaise: 0,
        advancePaidMonths: 0,
        advancePartialPaise: 0,
        advanceCreditPaise: 0,
        totalReceivedPaise: 0,
        outstandingPaise: 0,
        status: FeeAccountStatus.unconfigured,
      );
    }

    // FIFO month-by-month allocation
    int remaining = totalReceivedPaise;
    int fullyPaidMonths = 0;
    int partiallyPaidMonths = 0;
    int unpaidMonths = 0;
    int partialMonthPaidPaise = 0;
    int partialMonthRemainingPaise = 0;

    for (int m = 0; m < totalPayableMonths; m++) {
      final monthObligation = (m == totalPayableMonths - 1)
          ? (totalPayablePaise - monthlyFeePaise * (totalPayableMonths - 1))
          : monthlyFeePaise;
      final alloc = remaining >= monthObligation ? monthObligation : remaining;
      remaining -= alloc;

      if (alloc >= monthObligation) {
        fullyPaidMonths++;
      } else if (alloc > 0) {
        partiallyPaidMonths++;
        partialMonthPaidPaise = alloc;
        partialMonthRemainingPaise = monthObligation - alloc;
      } else {
        unpaidMonths++;
      }
    }

    final advanceCreditPaise = remaining;
    final advancePaidMonths =
        monthlyFeePaise > 0 ? (advanceCreditPaise ~/ monthlyFeePaise) : 0;
    final advancePartialPaise =
        monthlyFeePaise > 0 ? (advanceCreditPaise % monthlyFeePaise) : advanceCreditPaise;
    final outstandingPaise =
        totalPayablePaise > totalReceivedPaise ? (totalPayablePaise - totalReceivedPaise) : 0;

    final FeeAccountStatus status;
    if (totalReceivedPaise <= 0) {
      status = FeeAccountStatus.unpaid;
    } else if (outstandingPaise > 0) {
      status = FeeAccountStatus.partiallyPaid;
    } else if (advanceCreditPaise > 0) {
      status = FeeAccountStatus.advancePaid;
    } else {
      status = FeeAccountStatus.paidInFull;
    }

    final isOneTime = feeStructure != null &&
        feeStructure.frequency.trim().toLowerCase() == 'one-time';
    final DateTime? nextDueDate = (student.leftOn == null &&
            feeStructure != null &&
            feeStructure.isActive &&
            monthlyFeePaise > 0 &&
            !isOneTime)
        ? addMonthsClamped(
            student.admissionDate,
            fullyPaidMonths + advancePaidMonths,
          )
        : null;

    return FeeAccountSummary(
      totalPayableMonths: totalPayableMonths,
      monthlyFeePaise: monthlyFeePaise,
      totalPayablePaise: totalPayablePaise,
      fullyPaidMonths: fullyPaidMonths,
      partiallyPaidMonths: partiallyPaidMonths,
      unpaidMonths: unpaidMonths,
      remainingPayableMonths: unpaidMonths + partiallyPaidMonths,
      partialMonthPaidPaise: partialMonthPaidPaise,
      partialMonthRemainingPaise: partialMonthRemainingPaise,
      advancePaidMonths: advancePaidMonths,
      advancePartialPaise: advancePartialPaise,
      advanceCreditPaise: advanceCreditPaise,
      totalReceivedPaise: totalReceivedPaise,
      outstandingPaise: outstandingPaise,
      status: status,
      nextDueDate: nextDueDate,
    );
  }
}

/// Deterministic helper for encoding/decoding user-selected paid months
/// (`YYYY-MM`) on [FeePaymentModel.notes] without breaking SQLite/Firestore schemas.
class FeePaymentMonths {
  static final RegExp _tagRegex = RegExp(r'\[MONTHS:([0-9,\-]+)\]');
  static const List<String> _monthNames = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String toYearMonth(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}';

  static String formatMonthLabel(String ym) {
    final parts = ym.split('-');
    if (parts.length != 2) return ym;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (y == null || m == null || m < 1 || m > 12) return ym;
    return '${_monthNames[m - 1]} $y';
  }

  static List<String> extractMonths(FeePaymentModel payment) {
    final match = _tagRegex.firstMatch(payment.notes);
    if (match != null) {
      final raw = match.group(1) ?? '';
      final parsed = raw
          .split(',')
          .map((s) => s.trim())
          .where((s) => RegExp(r'^\d{4}-\d{2}$').hasMatch(s))
          .toList();
      if (parsed.isNotEmpty) return parsed;
    }
    return [toYearMonth(payment.paymentDate)];
  }

  static String stripMonthsTag(String notes) =>
      notes.replaceAll(_tagRegex, '').trim();

  static String attachMonths(String notes, List<String> months) {
    final clean = stripMonthsTag(notes);
    final valid = months
        .map((s) => s.trim())
        .where((s) => RegExp(r'^\d{4}-\d{2}$').hasMatch(s))
        .toSet()
        .toList()
      ..sort();
    if (valid.isEmpty) return clean;
    final tag = '[MONTHS:${valid.join(',')}]';
    return clean.isEmpty ? tag : '$clean $tag';
  }

  static List<String> generateSelectableMonths({DateTime? anchor}) {
    final base = anchor ?? DateTime.now();
    final result = <String>[];
    for (int offset = -3; offset <= 8; offset++) {
      final d = DateTime(base.year, base.month + offset, 1);
      result.add(toYearMonth(d));
    }
    return result;
  }

  static List<String> generateSelectableMonthsForStudent(
    StudentModel? student, {
    DateTime? anchor,
    int futureMonths = 6,
  }) {
    if (student == null) {
      return generateSelectableMonths(anchor: anchor);
    }
    final now = anchor ?? DateTime.now();
    final start = DateTime(student.admissionDate.year, student.admissionDate.month, 1);
    final end = DateTime(now.year, now.month + futureMonths, 1);
    final effectiveEnd = end.isBefore(start) ? start : end;
    final result = <String>[];
    var cursor = start;
    while (!cursor.isAfter(effectiveEnd)) {
      result.add(toYearMonth(cursor));
      cursor = DateTime(cursor.year, cursor.month + 1, 1);
    }
    return result;
  }

  static List<String> paidMonthsForStudent(
    String studentId,
    List<FeePaymentModel> payments,
  ) {
    final set = <String>{};
    for (final p in payments) {
      if (p.studentId != studentId || p.status != FeePaymentStatus.success) {
        continue;
      }
      set.addAll(extractMonths(p));
    }
    final list = set.toList()..sort();
    return list;
  }
}

