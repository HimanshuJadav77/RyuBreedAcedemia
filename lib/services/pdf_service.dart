import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../core/fees/fee_accounting.dart';
import '../state/app_state.dart';

class PdfService {
  PdfService._();
  static final PdfService instance = PdfService._();

  // -------------------------------------------------------------
  // 1. FEE PAYMENT RECEIPT PDF
  // -------------------------------------------------------------

  Future<Uint8List> generateFeeReceiptBytes({
    required String instituteName,
    required String receiptNo,
    required StudentModel student,
    required double amountPaidNow,
    required String paymentMode,
    String? transactionId,
    String paymentStatus = 'PAID',
    FeeAccountSummary? feeSummary,
    List<String> paidMonths = const [],
    DateTime? paymentDate,
    String? notes,
  }) async {
    final pdf = pw.Document();
    final effectiveDate = paymentDate ?? DateTime.now();
    final nowFormatted = DateFormat('dd MMM yyyy, hh:mm a').format(effectiveDate);
    final totalFee = feeSummary != null
        ? (feeSummary.totalPayable > 0
            ? feeSummary.totalPayable
            : feeSummary.totalReceived + feeSummary.outstanding)
        : (student.feePaid + student.feeDue);
    final cumulativePaid = feeSummary?.totalReceived ?? student.feePaid;
    final remainingDue = feeSummary?.outstanding ?? student.feeDue;
    final advanceCredit = feeSummary?.advanceCredit ?? 0.0;
    final paidMonthsLabel = paidMonths
        .map((m) => RegExp(r'^\d{4}-\d{2}$').hasMatch(m) ? FeePaymentMonths.formatMonthLabel(m) : m)
        .where((m) => m.trim().isNotEmpty)
        .join(', ');
    final paidCountText = feeSummary != null && feeSummary.totalPayableMonths > 0
        ? ' (${feeSummary.fullyPaidMonths} of ${feeSummary.totalPayableMonths} month(s) paid)'
        : '';
    final unpaidDetailText = feeSummary != null &&
            (feeSummary.unpaidMonths > 0 || feeSummary.partiallyPaidMonths > 0)
        ? ' (${feeSummary.unpaidMonths} unpaid${feeSummary.partiallyPaidMonths > 0 ? ', ${feeSummary.partiallyPaidMonths} partial' : ''})'
        : '';

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Header
              pw.Container(
                padding: const pw.EdgeInsets.all(16),
                decoration: pw.BoxDecoration(
                  color: PdfColors.blue900,
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          instituteName.toUpperCase(),
                          style: pw.TextStyle(
                            fontSize: 18,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.white,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'OFFICIAL FEE PAYMENT RECEIPT',
                          style: pw.TextStyle(
                            fontSize: 11,
                            letterSpacing: 1.2,
                            color: PdfColors.blue100,
                          ),
                        ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          'RECEIPT NO: $receiptNo',
                          style: pw.TextStyle(
                            fontSize: 12,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.white,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'Date: $nowFormatted',
                          style: const pw.TextStyle(
                            fontSize: 10,
                            color: PdfColors.blue100,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 24),

              // Student & Academic Info Cards
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Container(
                      padding: const pw.EdgeInsets.all(12),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: PdfColors.grey300),
                        borderRadius: pw.BorderRadius.circular(6),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            'STUDENT DETAILS',
                            style: pw.TextStyle(
                              fontSize: 10,
                              fontWeight: pw.FontWeight.bold,
                              color: PdfColors.grey700,
                            ),
                          ),
                          pw.Divider(color: PdfColors.grey300, thickness: 0.5),
                          _buildPdfRow('Student Name:', student.name),
                          _buildPdfRow('Student ID:', student.id),
                          _buildPdfRow('Roll Number:', student.rollNo),
                          _buildPdfRow('Contact Phone:', student.phone),
                        ],
                      ),
                    ),
                  ),
                  pw.SizedBox(width: 16),
                  pw.Expanded(
                    child: pw.Container(
                      padding: const pw.EdgeInsets.all(12),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: PdfColors.grey300),
                        borderRadius: pw.BorderRadius.circular(6),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            'CLASS & COURSE DETAILS',
                            style: pw.TextStyle(
                              fontSize: 10,
                              fontWeight: pw.FontWeight.bold,
                              color: PdfColors.grey700,
                            ),
                          ),
                          pw.Divider(color: PdfColors.grey300, thickness: 0.5),
                          _buildPdfRow('Batch / Class:', student.batch),
                          _buildPdfRow('Parent / Guardian:', student.parentName),
                          _buildPdfRow('Parent Phone:', student.parentPhone),
                          _buildPdfRow('Academic Status:', student.status),
                        ],
                      ),
                    ),
                  ),
                ],
              ),

              pw.SizedBox(height: 24),

              // Fee Ledger Table
              pw.Container(
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Table(
                  border: pw.TableBorder.symmetric(
                    inside: const pw.BorderSide(color: PdfColors.grey300, width: 0.5),
                  ),
                  columnWidths: {
                    0: const pw.FlexColumnWidth(3),
                    1: const pw.FlexColumnWidth(2),
                  },
                  children: [
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(8),
                          child: pw.Text('Description', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(8),
                          child: pw.Text('Amount (INR)', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11)),
                        ),
                      ],
                    ),
                    pw.TableRow(
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(8),
                          child: pw.Text('Total Payable Fee (${student.batch})'),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(8),
                          child: pw.Text('INR ${totalFee.toStringAsFixed(2)}', textAlign: pw.TextAlign.right),
                        ),
                      ],
                    ),
                    pw.TableRow(
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(8),
                          child: pw.Text('Amount Paid in this Transaction', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(8),
                          child: pw.Text('INR ${amountPaidNow.toStringAsFixed(2)}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
                        ),
                      ],
                    ),
                    if (paidMonthsLabel.isNotEmpty)
                      pw.TableRow(
                        children: [
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(8),
                            child: pw.Text('Paid Month(s) (This Receipt)'),
                          ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(8),
                            child: pw.Text(paidMonthsLabel, textAlign: pw.TextAlign.right),
                          ),
                        ],
                      ),
                    pw.TableRow(
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(8),
                          child: pw.Text('Total Cumulative Paid$paidCountText'),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(8),
                          child: pw.Text('INR ${cumulativePaid.toStringAsFixed(2)}', textAlign: pw.TextAlign.right),
                        ),
                      ],
                    ),
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(color: PdfColors.grey100),
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(8),
                          child: pw.Text(
                            'Remaining Balance Due$unpaidDetailText',
                            style: pw.TextStyle(
                              fontWeight: pw.FontWeight.bold,
                              color: remainingDue > 0 ? PdfColors.red800 : PdfColors.green800,
                            ),
                          ),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(8),
                          child: pw.Text(
                            'INR ${remainingDue.toStringAsFixed(2)}',
                            textAlign: pw.TextAlign.right,
                            style: pw.TextStyle(
                              fontWeight: pw.FontWeight.bold,
                              color: remainingDue > 0 ? PdfColors.red800 : PdfColors.green800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (advanceCredit > 0)
                      pw.TableRow(
                        children: [
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(8),
                            child: pw.Text('Advance Fee Credit', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.teal800)),
                          ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(8),
                            child: pw.Text('INR ${advanceCredit.toStringAsFixed(2)}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.teal800)),
                          ),
                        ],
                      ),
                    if (feeSummary != null)
                      pw.TableRow(
                        children: [
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(8),
                            child: pw.Text('Account Fee Status'),
                          ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(8),
                            child: pw.Text(feeSummary.statusLabel, textAlign: pw.TextAlign.right, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                          ),
                        ],
                      ),
                  ],
                ),
              ),

              pw.SizedBox(height: 20),

              // Payment Metadata
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  color: PdfColors.grey100,
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('Payment Mode: $paymentMode', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800)),
                        if (transactionId != null && transactionId.isNotEmpty)
                          pw.Text('Transaction ID: $transactionId', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800)),
                        pw.Text('Status: $paymentStatus', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.green800)),
                      ],
                    ),
                    if (notes != null && notes.trim().isNotEmpty) ...[
                      pw.SizedBox(height: 4),
                      pw.Text('Notes: ${notes.trim()}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                    ],
                  ],
                ),
              ),

              pw.Spacer(),

              // Signatures & Stamp
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: PdfColors.blue800, width: 1.5),
                          borderRadius: pw.BorderRadius.circular(4),
                        ),
                        child: pw.Text(
                          'AUTHORIZED STAMP\n$instituteName',
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.blue800),
                        ),
                      ),
                      pw.SizedBox(height: 6),
                      pw.Text(
                        '* Computer-generated receipt. Verified by RyuBreed Academia.',
                        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Container(
                        width: 140,
                        decoration: const pw.BoxDecoration(
                          border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey700, width: 1)),
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text('Accounts Officer Signature', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800)),
                    ],
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  // -------------------------------------------------------------
  // 2. PARENT ATTENDANCE & CLASSWORK REPORT PDF
  // -------------------------------------------------------------

  Future<Uint8List> generateParentReportBytes({
    required String instituteName,
    required StudentModel student,
    required List<HomeworkModel> recentClasswork,
    required List<TestModel> recentTests,
  }) async {
    final pdf = pw.Document();
    final reportDate = DateFormat('dd MMMM yyyy').format(DateTime.now());

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Header
              pw.Container(
                padding: const pw.EdgeInsets.all(16),
                decoration: pw.BoxDecoration(
                  color: PdfColors.blue800,
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          instituteName.toUpperCase(),
                          style: pw.TextStyle(
                            fontSize: 17,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.white,
                          ),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          'STUDENT PROGRESS & ACADEMIC REPORT FOR PARENTS',
                          style: pw.TextStyle(
                            fontSize: 10,
                            letterSpacing: 1.1,
                            color: PdfColors.blue100,
                          ),
                        ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          'Date: $reportDate',
                          style: const pw.TextStyle(fontSize: 10, color: PdfColors.white),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Container(
                          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: pw.BoxDecoration(
                            color: PdfColors.green700,
                            borderRadius: pw.BorderRadius.circular(4),
                          ),
                          child: pw.Text(
                            'CONFIDENTIAL',
                            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 20),

              // Student Header Summary Card (Professional Look)
              pw.Container(
                padding: const pw.EdgeInsets.all(16),
                decoration: pw.BoxDecoration(
                  color: PdfColors.white,
                  border: pw.Border.all(color: PdfColors.blue900, width: 1.5),
                  borderRadius: pw.BorderRadius.circular(8),
                  boxShadow: const [
                    pw.BoxShadow(color: PdfColors.grey300, offset: PdfPoint(0, 2), blurRadius: 4),
                  ],
                ),
                child: pw.Row(
                  children: [
                    // Avatar Placeholder
                    pw.Container(
                      width: 50,
                      height: 50,
                      decoration: const pw.BoxDecoration(
                        color: PdfColors.blue50,
                        shape: pw.BoxShape.circle,
                      ),
                      child: pw.Center(
                        child: pw.Text(
                          student.name.isNotEmpty ? student.name[0].toUpperCase() : 'S',
                          style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900),
                        ),
                      ),
                    ),
                    pw.SizedBox(width: 16),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            student.name.toUpperCase(),
                            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900),
                          ),
                          pw.SizedBox(height: 4),
                          _buildPdfRow('Roll Number:', student.rollNo),
                          _buildPdfRow('Enrolled Batch:', student.batch),
                          _buildPdfRow('Parent Name:', student.parentName),
                        ],
                      ),
                    ),
                    pw.Container(
                      width: 1,
                      height: 50,
                      color: PdfColors.grey300,
                    ),
                    pw.SizedBox(width: 16),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        _buildPdfRow('Contact:', student.parentPhone),
                        _buildPdfRow('Current Fee Due:', 'INR ${student.feeDue.toStringAsFixed(2)}'),
                        _buildPdfRow('Attendance:', '${student.attendancePct}% (${student.attendanceToday})'),
                      ],
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 20),

              // Section 1: Attendance Analysis
              pw.Text(
                '1. ATTENDANCE & DISCIPLINE SUMMARY',
                style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900),
              ),
              pw.SizedBox(height: 6),
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
                  children: [
                    _buildMetricBox('Overall Attendance', '${student.attendancePct}%', PdfColors.blue800),
                    _buildMetricBox("Today's Status", student.attendanceToday, student.attendanceToday == 'Present' ? PdfColors.green800 : PdfColors.red800),
                    _buildMetricBox('Current Standing', student.attendancePct >= 90 ? 'Regular' : 'Attention Needed', student.attendancePct >= 90 ? PdfColors.green800 : PdfColors.orange800),
                  ],
                ),
              ),

              pw.SizedBox(height: 18),

              // Section 2: Class Work & Homework Topics Covered
              pw.Text(
                '2. CLASS WORK & HOMEWORK ASSIGNMENTS',
                style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900),
              ),
              pw.SizedBox(height: 6),
              pw.Container(
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Table(
                  border: pw.TableBorder.symmetric(
                    inside: const pw.BorderSide(color: PdfColors.grey300, width: 0.5),
                  ),
                  columnWidths: {
                    0: const pw.FlexColumnWidth(3),
                    1: const pw.FlexColumnWidth(2),
                    2: const pw.FlexColumnWidth(2),
                  },
                  children: [
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text('Classwork / Homework Topic', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text('Deadline / Date', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text('Batch Submission', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                        ),
                      ],
                    ),
                    for (final hw in recentClasswork.take(3))
                      pw.TableRow(
                        children: [
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(6),
                            child: pw.Text(hw.title, style: const pw.TextStyle(fontSize: 9)),
                          ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(6),
                            child: pw.Text(hw.deadline, style: const pw.TextStyle(fontSize: 9)),
                          ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(6),
                            child: pw.Text('${hw.submitted}/${hw.total} submitted', textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 9)),
                          ),
                        ],
                      ),
                  ],
                ),
              ),

              pw.SizedBox(height: 18),

              // Section 3: Recent Test Performance
              pw.Text(
                '3. RECENT TEST & EXAM PERFORMANCE',
                style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900),
              ),
              pw.SizedBox(height: 6),
              pw.Container(
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Table(
                  border: pw.TableBorder.symmetric(
                    inside: const pw.BorderSide(color: PdfColors.grey300, width: 0.5),
                  ),
                  columnWidths: {
                    0: const pw.FlexColumnWidth(3),
                    1: const pw.FlexColumnWidth(1.5),
                    2: const pw.FlexColumnWidth(1.5),
                    3: const pw.FlexColumnWidth(1.5),
                  },
                  children: [
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                      children: [
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text('Test Assessment', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text('Total Marks', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text('Class Average', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Text('Status', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                        ),
                      ],
                    ),
                    for (final t in recentTests.take(2))
                      pw.TableRow(
                        children: [
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(6),
                            child: pw.Text(t.title, style: const pw.TextStyle(fontSize: 9)),
                          ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(6),
                            child: pw.Text('${t.totalMarks} Marks', style: const pw.TextStyle(fontSize: 9)),
                          ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(6),
                            child: pw.Text('${t.avgScore}%', style: const pw.TextStyle(fontSize: 9)),
                          ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(6),
                            child: pw.Text(t.status, textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 9, color: PdfColors.blue800)),
                          ),
                        ],
                      ),
                  ],
                ),
              ),

              pw.Spacer(),

              // Remarks & Footer
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  color: PdfColors.grey100,
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Row(
                  children: [
                    pw.Expanded(
                      child: pw.Text(
                        'Faculty Remarks: Regular in attendance and attentive in classwork. Keep up the high standard.',
                        style: pw.TextStyle(fontSize: 9, fontStyle: pw.FontStyle.italic, color: PdfColors.grey800),
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 12),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Authorized Head of Institute: $instituteName', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                  pw.Text('Generated by RyuBreed Academia App', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey500)),
                ],
              ),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  // -------------------------------------------------------------
  // PRINT & SHARE WRAPPERS
  // -------------------------------------------------------------

  Future<void> printOrShareReceipt({
    required String instituteName,
    required String receiptNo,
    required StudentModel student,
    required double amountPaidNow,
    required String paymentMode,
    String? transactionId,
    String paymentStatus = 'PAID',
    FeeAccountSummary? feeSummary,
    List<String> paidMonths = const [],
    DateTime? paymentDate,
    String? notes,
  }) async {
    final bytes = await generateFeeReceiptBytes(
      instituteName: instituteName,
      receiptNo: receiptNo,
      student: student,
      amountPaidNow: amountPaidNow,
      paymentMode: paymentMode,
      transactionId: transactionId,
      paymentStatus: paymentStatus,
      feeSummary: feeSummary,
      paidMonths: paidMonths,
      paymentDate: paymentDate,
      notes: notes,
    );

    await Printing.sharePdf(
      bytes: bytes,
      filename: 'Receipt_${student.rollNo}_$receiptNo.pdf',
    );
  }

  Future<void> printOrShareParentReport({
    required String instituteName,
    required StudentModel student,
    required List<HomeworkModel> recentClasswork,
    required List<TestModel> recentTests,
  }) async {
    final bytes = await generateParentReportBytes(
      instituteName: instituteName,
      student: student,
      recentClasswork: recentClasswork,
      recentTests: recentTests,
    );

    await Printing.sharePdf(
      bytes: bytes,
      filename: 'Parent_Report_${student.rollNo}.pdf',
    );
  }

  // -------------------------------------------------------------
  // 3. INSTITUTE EXECUTIVE SUMMARY REPORT PDF
  // -------------------------------------------------------------

  Future<Uint8List> generateInstituteReportBytes({
    required String instituteName,
    required int totalStudents,
    required int totalBatches,
    required double totalFeeCollected,
    required double totalFeeDue,
    required double averageAttendancePct,
    required List<BatchModel> batches,
  }) async {
    final pdf = pw.Document();
    final reportDate = DateFormat('dd MMMM yyyy').format(DateTime.now());

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.all(16),
                decoration: pw.BoxDecoration(
                  color: PdfColors.blue800,
                  borderRadius: pw.BorderRadius.circular(8),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          instituteName.toUpperCase(),
                          style: pw.TextStyle(
                            fontSize: 18,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.white,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'OFFICIAL EXECUTIVE SUMMARY & PERFORMANCE REPORT',
                          style: pw.TextStyle(
                            fontSize: 10,
                            letterSpacing: 1.1,
                            color: PdfColors.blue100,
                          ),
                        ),
                      ],
                    ),
                    pw.Text(
                      'Date: $reportDate',
                      style: const pw.TextStyle(fontSize: 10, color: PdfColors.white),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 20),

              // KPI Metrics Row
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
                  children: [
                    _buildMetricBox('Total Students', '$totalStudents', PdfColors.blue900),
                    _buildMetricBox('Active Batches', '$totalBatches', PdfColors.blue900),
                    _buildMetricBox('Avg Attendance', '${averageAttendancePct.toStringAsFixed(1)}%', PdfColors.green800),
                    _buildMetricBox('Fee Collected', 'INR ${totalFeeCollected.toStringAsFixed(0)}', PdfColors.green800),
                    _buildMetricBox('Pending Dues', 'INR ${totalFeeDue.toStringAsFixed(0)}', PdfColors.red800),
                  ],
                ),
              ),
              pw.SizedBox(height: 24),

              // Batches Breakdown Table
              pw.Text(
                'BATCH-WISE ENROLLMENT & UTILIZATION',
                style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900),
              ),
              pw.SizedBox(height: 8),
              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey300),
                children: [
                  pw.TableRow(
                    decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                    children: [
                      pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Batch Name', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
                      pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Subject', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
                      pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Teacher', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
                      pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Enrolled', textAlign: pw.TextAlign.center, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
                      pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('Capacity', textAlign: pw.TextAlign.center, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
                    ],
                  ),
                  for (final b in batches)
                    pw.TableRow(
                      children: [
                        pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(b.name, style: const pw.TextStyle(fontSize: 9))),
                        pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(b.subject, style: const pw.TextStyle(fontSize: 9))),
                        pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(b.teacher, style: const pw.TextStyle(fontSize: 9))),
                        pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('${b.enrolled}', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 9))),
                        pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text('${b.capacity}', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 9))),
                      ],
                    ),
                ],
              ),
              pw.Spacer(),

              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Authorized Head of Institute: $instituteName', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                  pw.Text('Generated by RyuBreed Academia App', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey500)),
                ],
              ),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  Future<void> printOrShareInstituteReport({
    required String instituteName,
    required int totalStudents,
    required int totalBatches,
    required double totalFeeCollected,
    required double totalFeeDue,
    required double averageAttendancePct,
    required List<BatchModel> batches,
  }) async {
    final bytes = await generateInstituteReportBytes(
      instituteName: instituteName,
      totalStudents: totalStudents,
      totalBatches: totalBatches,
      totalFeeCollected: totalFeeCollected,
      totalFeeDue: totalFeeDue,
      averageAttendancePct: averageAttendancePct,
      batches: batches,
    );

    await Printing.sharePdf(
      bytes: bytes,
      filename: 'Institute_Performance_Report.pdf',
    );
  }

  // Helper row builder
  static pw.Widget _buildPdfRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700),
          ),
          pw.SizedBox(width: 4),
          pw.Expanded(
            child: pw.Text(
              value,
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.black),
              overflow: pw.TextOverflow.clip,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildMetricBox(String label, String value, PdfColor valueColor) {
    return pw.Column(
      children: [
        pw.Text(
          value,
          style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: valueColor),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          label,
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
        ),
      ],
    );
  }
}
