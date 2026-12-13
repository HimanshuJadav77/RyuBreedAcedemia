import 'dart:typed_data';
import 'package:excel/excel.dart';
import '../../../state/app_state.dart';
import '../../../database/sqlite_service.dart';

/// Representation of a parsed row from an Excel spreadsheet.
class StudentImportRow {
  final int rowNumber;
  final String rawName;
  final String rawRollNo;
  final String rawBatch;
  final String rawPhone;
  final String rawParentName;
  final String rawParentPhone;
  final String rawStatus;
  final String rawAdmissionDate;
  final String rawBatchId;
  final String rawFeeDue;
  final String rawFeePaid;

  final List<String> errors;
  final bool isDuplicate;
  bool isSelected;

  StudentImportRow({
    required this.rowNumber,
    required this.rawName,
    required this.rawRollNo,
    required this.rawBatch,
    required this.rawPhone,
    required this.rawParentName,
    required this.rawParentPhone,
    required this.rawStatus,
    this.rawAdmissionDate = '',
    this.rawBatchId = '',
    this.rawFeeDue = '',
    this.rawFeePaid = '',
    required this.errors,
    required this.isDuplicate,
    this.isSelected = true,
  });

  bool get isValid => errors.isEmpty && !isDuplicate;

  StudentModel toStudentModel({required String studentId, required String id}) {
    final cleanStatus = rawStatus.trim().isNotEmpty
        ? (rawStatus.trim().toLowerCase() == 'inactive'
            ? 'Inactive'
            : (rawStatus.trim().toLowerCase() == 'alumni' ? 'Alumni' : 'Active'))
        : 'Active';

    // Parse admission date if provided
    DateTime admissionDate = DateTime.now();
    if (rawAdmissionDate.trim().isNotEmpty) {
      try {
        final parsed = DateTime.parse(rawAdmissionDate.trim());
        admissionDate = parsed;
      } catch (_) {
        // Use default if parsing fails
      }
    }

    // Parse fee values if provided
    double feeDue = 0.0;
    double feePaid = 0.0;
    if (rawFeeDue.trim().isNotEmpty) {
      feeDue = double.tryParse(rawFeeDue.trim()) ?? 0.0;
    }
    if (rawFeePaid.trim().isNotEmpty) {
      feePaid = double.tryParse(rawFeePaid.trim()) ?? 0.0;
    }

    return StudentModel(
      id: id,
      studentId: studentId,
      name: rawName.trim(),
      rollNo: rawRollNo.trim(),
      batch: rawBatch.trim(),
      phone: rawPhone.trim(),
      parentName: rawParentName.trim(),
      parentPhone: rawParentPhone.trim(),
      attendancePct: 100.0,
      feeDue: feeDue,
      feePaid: feePaid,
      status: cleanStatus,
      admissionDate: admissionDate,
      attendanceToday: 'Present',
      avatarUrl: '👨‍🎓',
      recentRank: '-',
    );
  }
}

/// Result of parsing and validating an Excel workbook for student import.
class ExcelParseResult {
  final int totalRows;
  final int validRows;
  final int invalidRows;
  final int duplicateRows;
  final List<StudentImportRow> rows;
  final Map<String, String> mappedHeaders;
  final List<String> missingRequiredColumns;
  final String? sheetName;

  ExcelParseResult({
    required this.totalRows,
    required this.validRows,
    required this.invalidRows,
    required this.duplicateRows,
    required this.rows,
    required this.mappedHeaders,
    required this.missingRequiredColumns,
    this.sheetName,
  });

  bool get hasRequiredColumns => missingRequiredColumns.isEmpty;
}

/// Robust service for Excel (.xlsx) parsing, header normalization,
/// multi-row validation, duplicate detection, and sample template generation.
class StudentExcelService {
  static const String colName = 'Student Name';
  static const String colRoll = 'Roll Number';
  static const String colBatch = 'Batch';
  static const String colPhone = 'Student Phone';
  static const String colParentName = 'Parent Name';
  static const String colParentPhone = 'Parent Phone';
  static const String colStatus = 'Enrollment Status';
  static const String colAdmissionDate = 'Admission Date';
  static const String colBatchId = 'Batch ID';
  static const String colFeeDue = 'Fee Due (INR)';
  static const String colFeePaid = 'Fee Paid (INR)';

  /// Standard column header aliases for intelligent matching.
  static final Map<String, List<String>> headerAliases = {
    colName: [
      'student name',
      'student full name',
      'full name',
      'student_name',
      'studentfullname',
      'name',
      'student',
    ],
    colRoll: [
      'roll number',
      'roll no',
      'roll no.',
      'roll_number',
      'roll_no',
      'rollno',
      'roll',
      'enrollment no',
      'enrollment number',
    ],
    colBatch: [
      'batch',
      'classroom batch',
      'batch name',
      'batch_name',
      'classroom',
      'class',
      'section',
    ],
    colPhone: [
      'student phone',
      'student mobile',
      'student_phone',
      'student phone number',
      'phone',
      'mobile',
      'contact',
    ],
    colParentName: [
      'parent name',
      'parent / guardian name',
      'guardian name',
      'parent_name',
      'father name',
      'mother name',
      'parent',
      'guardian',
    ],
    colParentPhone: [
      'parent phone',
      'parent mobile',
      'parent phone (for whatsapp)',
      'parent phone (whatsapp)',
      'parent whatsapp',
      'whatsapp',
      'parent_phone',
      'guardian phone',
    ],
    colStatus: [
      'enrollment status',
      'status',
      'enrollment_status',
      'student status',
    ],
    colAdmissionDate: [
      'admission date',
      'date of admission',
      'admission_date',
      'doa',
      'join date',
      'joining date',
    ],
    colBatchId: [
      'batch id',
      'batch_id',
      'batchid',
    ],
    colFeeDue: [
      'fee due',
      'fee_due',
      'fees due',
      'outstanding fee',
      'balance due',
    ],
    colFeePaid: [
      'fee paid',
      'fee_paid',
      'fees paid',
      'paid amount',
    ],
  };

  /// Safely converts an Excel cell value to string preserving formatting and leading zeroes.
  static String extractCellValue(dynamic cell) {
    if (cell == null) return '';
    final val = cell.value;
    if (val == null) return '';

    if (val is TextCellValue) {
      return val.value.text?.trim() ?? '';
    }
    if (val is IntCellValue) {
      return val.value.toString();
    }
    if (val is DoubleCellValue) {
      final d = val.value;
      if (d == d.roundToDouble()) {
        return d.toInt().toString();
      }
      return d.toString();
    }
    if (val is DateCellValue) {
      return '${val.year}-${val.month.toString().padLeft(2, '0')}-${val.day.toString().padLeft(2, '0')}';
    }
    if (val is BoolCellValue) {
      return val.value ? 'true' : 'false';
    }

    final str = val.toString().trim();
    // Strip trailing .0 from floating numbers if they represent integers (e.g. roll numbers like 101.0)
    if (str.endsWith('.0') && double.tryParse(str) != null) {
      return str.substring(0, str.length - 2);
    }
    return str;
  }

  /// Parses bytes of an Excel file (.xlsx) and executes thorough validation.
  static ExcelParseResult parseAndValidate({
    required List<int> bytes,
    required List<String> availableBatches,
    required List<StudentModel> existingStudents,
    Map<String, int>? customColumnMapping,
  }) {
    final excel = Excel.decodeBytes(bytes);
    if (excel.tables.isEmpty) {
      return ExcelParseResult(
        totalRows: 0,
        validRows: 0,
        invalidRows: 0,
        duplicateRows: 0,
        rows: [],
        mappedHeaders: {},
        missingRequiredColumns: [colName, colRoll, colBatch],
      );
    }

    // Use first non-empty sheet
    String? selectedSheetName;
    Sheet? sheet;
    for (final name in excel.tables.keys) {
      final s = excel.tables[name];
      if (s != null && s.rows.isNotEmpty) {
        selectedSheetName = name;
        sheet = s;
        break;
      }
    }

    if (sheet == null || sheet.rows.isEmpty) {
      return ExcelParseResult(
        totalRows: 0,
        validRows: 0,
        invalidRows: 0,
        duplicateRows: 0,
        rows: [],
        mappedHeaders: {},
        missingRequiredColumns: [colName, colRoll, colBatch],
        sheetName: selectedSheetName,
      );
    }

    // 1. Identify Header Row
    final headerRow = sheet.rows.first;
    final columnIndices = <String, int>{};
    final mappedHeaders = <String, String>{};

    if (customColumnMapping != null) {
      columnIndices.addAll(customColumnMapping);
    } else {
      for (int c = 0; c < headerRow.length; c++) {
        final cellStr = extractCellValue(headerRow[c]).toLowerCase().trim();
        if (cellStr.isEmpty) continue;

        for (final entry in headerAliases.entries) {
          final standardKey = entry.key;
          if (columnIndices.containsKey(standardKey)) continue;

          for (final alias in entry.value) {
            if (cellStr == alias) {
              columnIndices[standardKey] = c;
              mappedHeaders[standardKey] = extractCellValue(headerRow[c]);
              break;
            }
          }
        }
      }
    }

    final missingRequired = <String>[];
    if (!columnIndices.containsKey(colName)) missingRequired.add(colName);
    if (!columnIndices.containsKey(colRoll)) missingRequired.add(colRoll);
    if (!columnIndices.containsKey(colBatch)) missingRequired.add(colBatch);

    if (missingRequired.isNotEmpty) {
      return ExcelParseResult(
        totalRows: sheet.rows.length - 1,
        validRows: 0,
        invalidRows: sheet.rows.length - 1,
        duplicateRows: 0,
        rows: [],
        mappedHeaders: mappedHeaders,
        missingRequiredColumns: missingRequired,
        sheetName: selectedSheetName,
      );
    }

    // 2. Parse and Validate Data Rows
    final nameIdx = columnIndices[colName]!;
    final rollIdx = columnIndices[colRoll]!;
    final batchIdx = columnIndices[colBatch]!;
    final phoneIdx = columnIndices[colPhone];
    final parentNameIdx = columnIndices[colParentName];
    final parentPhoneIdx = columnIndices[colParentPhone];
    final statusIdx = columnIndices[colStatus];
    final admissionDateIdx = columnIndices[colAdmissionDate];
    final batchIdIdx = columnIndices[colBatchId];
    final feeDueIdx = columnIndices[colFeeDue];
    final feePaidIdx = columnIndices[colFeePaid];

    final parsedRows = <StudentImportRow>[];
    final inMemoryDuplicates = <String>{}; // "batch:roll"

    int validCount = 0;
    int invalidCount = 0;
    int duplicateCount = 0;

    final lowerBatches = availableBatches.map((b) => b.trim().toLowerCase()).toSet();

    for (int r = 1; r < sheet.rows.length; r++) {
      final row = sheet.rows[r];
      if (row.isEmpty) continue;

      // Extract raw values
      final rawName = nameIdx < row.length ? extractCellValue(row[nameIdx]) : '';
      final rawRollNo = rollIdx < row.length ? extractCellValue(row[rollIdx]) : '';
      final rawBatch = batchIdx < row.length ? extractCellValue(row[batchIdx]) : '';
      final rawPhone = (phoneIdx != null && phoneIdx < row.length) ? extractCellValue(row[phoneIdx]) : '';
      final rawParentName = (parentNameIdx != null && parentNameIdx < row.length) ? extractCellValue(row[parentNameIdx]) : '';
      final rawParentPhone = (parentPhoneIdx != null && parentPhoneIdx < row.length) ? extractCellValue(row[parentPhoneIdx]) : '';
      final rawStatus = (statusIdx != null && statusIdx < row.length) ? extractCellValue(row[statusIdx]) : '';
      final rawAdmissionDate = (admissionDateIdx != null && admissionDateIdx < row.length) ? extractCellValue(row[admissionDateIdx]) : '';
      final rawBatchId = (batchIdIdx != null && batchIdIdx < row.length) ? extractCellValue(row[batchIdIdx]) : '';
      final rawFeeDue = (feeDueIdx != null && feeDueIdx < row.length) ? extractCellValue(row[feeDueIdx]) : '';
      final rawFeePaid = (feePaidIdx != null && feePaidIdx < row.length) ? extractCellValue(row[feePaidIdx]) : '';

      // Skip completely empty rows
      if (rawName.isEmpty &&
          rawRollNo.isEmpty &&
          rawBatch.isEmpty &&
          rawPhone.isEmpty &&
          rawParentName.isEmpty &&
          rawParentPhone.isEmpty &&
          rawAdmissionDate.isEmpty &&
          rawBatchId.isEmpty &&
          rawFeeDue.isEmpty &&
          rawFeePaid.isEmpty) {
        continue;
      }

      final errors = <String>[];
      bool isDuplicate = false;

      // Validate Student Name
      if (rawName.isEmpty) {
        errors.add('Missing student name');
      }

      // Validate Roll Number
      if (rawRollNo.isEmpty) {
        errors.add('Missing roll number');
      }

      // Validate Batch
      if (rawBatch.isEmpty) {
        errors.add('Missing classroom batch');
      } else if (!lowerBatches.contains(rawBatch.trim().toLowerCase())) {
        errors.add('Unknown batch "$rawBatch" (not found in institute)');
      }

      // Validate Student Phone (optional, but if present must be >= 10 digits)
      if (rawPhone.isNotEmpty) {
        final digits = rawPhone.replaceAll(RegExp(r'\D'), '');
        if (digits.length < 10) {
          errors.add('Student phone must be at least 10 digits');
        }
      }

      // Validate Parent Phone (optional, but if present must be >= 10 digits)
      if (rawParentPhone.isNotEmpty) {
        final digits = rawParentPhone.replaceAll(RegExp(r'\D'), '');
        if (digits.length < 10) {
          errors.add('Parent phone must be at least 10 digits');
        }
      }

      // Validate Status
      if (rawStatus.isNotEmpty) {
        final s = rawStatus.toLowerCase();
        if (s != 'active' && s != 'inactive' && s != 'alumni') {
          errors.add('Invalid status "$rawStatus" (allowed: Active, Inactive, Alumni)');
        }
      }

      // Validate Admission Date (optional)
      if (rawAdmissionDate.isNotEmpty) {
        try {
          DateTime.parse(rawAdmissionDate.trim());
        } catch (_) {
          errors.add('Invalid admission date format "$rawAdmissionDate" (expected YYYY-MM-DD)');
        }
      }

      // Validate Fee Due (optional)
      if (rawFeeDue.isNotEmpty) {
        if (double.tryParse(rawFeeDue.trim()) == null) {
          errors.add('Invalid fee due amount "$rawFeeDue" (must be a number)');
        }
      }

      // Validate Fee Paid (optional)
      if (rawFeePaid.isNotEmpty) {
        if (double.tryParse(rawFeePaid.trim()) == null) {
          errors.add('Invalid fee paid amount "$rawFeePaid" (must be a number)');
        }
      }

      // Validate duplicate roll number within the current workbook
      if (rawRollNo.isNotEmpty && rawBatch.isNotEmpty) {
        final key = '${rawBatch.trim().toLowerCase()}:${rawRollNo.trim().toLowerCase()}';
        if (inMemoryDuplicates.contains(key)) {
          errors.add('Duplicate roll #$rawRollNo in batch "$rawBatch" within this file');
        } else {
          inMemoryDuplicates.add(key);
        }

        // Validate duplicate roll number against database records
        final existsInDb = existingStudents.any(
          (s) =>
              s.batch.trim().toLowerCase() == rawBatch.trim().toLowerCase() &&
              s.rollNo.trim().toLowerCase() == rawRollNo.trim().toLowerCase(),
        );

        if (existsInDb) {
          isDuplicate = true;
          // By policy, duplicates are skipped by default
        }
      }

      final importRow = StudentImportRow(
        rowNumber: r + 1, // 1-indexed Excel row
        rawName: rawName,
        rawRollNo: rawRollNo,
        rawBatch: rawBatch,
        rawPhone: rawPhone,
        rawParentName: rawParentName,
        rawParentPhone: rawParentPhone,
        rawStatus: rawStatus,
        rawAdmissionDate: rawAdmissionDate,
        rawBatchId: rawBatchId,
        rawFeeDue: rawFeeDue,
        rawFeePaid: rawFeePaid,
        errors: errors,
        isDuplicate: isDuplicate,
        isSelected: errors.isEmpty && !isDuplicate,
      );

      if (errors.isNotEmpty) {
        invalidCount++;
      } else if (isDuplicate) {
        duplicateCount++;
      } else {
        validCount++;
      }

      parsedRows.add(importRow);
    }

    return ExcelParseResult(
      totalRows: parsedRows.length,
      validRows: validCount,
      invalidRows: invalidCount,
      duplicateRows: duplicateCount,
      rows: parsedRows,
      mappedHeaders: mappedHeaders,
      missingRequiredColumns: [],
      sheetName: selectedSheetName,
    );
  }

  /// Generates a clean .xlsx sample template workbook with headers and illustrative data.
  static Uint8List generateSampleTemplate({List<String>? sampleBatches}) {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    final sheet = excel[defaultSheet];

    // Header row - includes optional template fields
    sheet.appendRow([
      TextCellValue('Student Name'),
      TextCellValue('Roll Number'),
      TextCellValue('Batch'),
      TextCellValue('Student Phone'),
      TextCellValue('Parent Name'),
      TextCellValue('Parent Phone'),
      TextCellValue('Enrollment Status'),
      TextCellValue('Admission Date'),
      TextCellValue('Batch ID'),
      TextCellValue('Fee Due (INR)'),
      TextCellValue('Fee Paid (INR)'),
    ]);

    final batch1 = (sampleBatches != null && sampleBatches.isNotEmpty) ? sampleBatches[0] : 'Batch A';
    final batch2 = (sampleBatches != null && sampleBatches.length > 1) ? sampleBatches[1] : batch1;

    // Example Row 1
    sheet.appendRow([
      TextCellValue('Aarav Sharma'),
      TextCellValue('101'),
      TextCellValue(batch1),
      TextCellValue('9876543210'),
      TextCellValue('Rajesh Sharma'),
      TextCellValue('9876543211'),
      TextCellValue('Active'),
      TextCellValue('2025-06-01'),
      TextCellValue('batch_001'),
      TextCellValue('250.00'),
      TextCellValue('5000.00'),
    ]);

    // Example Row 2
    sheet.appendRow([
      TextCellValue('Priya Patel'),
      TextCellValue('102'),
      TextCellValue(batch1),
      TextCellValue('9876543212'),
      TextCellValue('Dinesh Patel'),
      TextCellValue('9876543213'),
      TextCellValue('Active'),
      TextCellValue('2025-06-15'),
      TextCellValue('batch_001'),
      TextCellValue('0.00'),
      TextCellValue('10000.00'),
    ]);

    // Example Row 3
    sheet.appendRow([
      TextCellValue('Rohan Mehta'),
      TextCellValue('103'),
      TextCellValue(batch2),
      TextCellValue(''),
      TextCellValue('Suresh Mehta'),
      TextCellValue('9876543214'),
      TextCellValue('Active'),
      TextCellValue('2025-07-01'),
      TextCellValue('batch_002'),
      TextCellValue('1500.00'),
      TextCellValue('0.00'),
    ]);

    final encoded = excel.encode();
    return Uint8List.fromList(encoded ?? []);
  }

  /// Exports the provided students list to an Excel workbook (.xlsx).
  /// Uses streaming-friendly batch writing to reduce memory usage for large exports.
  static Uint8List exportStudentsToExcel(List<StudentModel> students) {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    final sheet = excel[defaultSheet];

    // Header row - includes all fields for comprehensive export
    sheet.appendRow([
      TextCellValue('Student ID'),
      TextCellValue('Student Name'),
      TextCellValue('Roll Number'),
      TextCellValue('Batch'),
      TextCellValue('Batch ID'), // Optional field (not in model, left empty for now)
      TextCellValue('Phone'),
      TextCellValue('Parent Name'),
      TextCellValue('Parent Phone'),
      TextCellValue('Attendance %'),
      TextCellValue('Fee Due (INR)'),
      TextCellValue('Fee Paid (INR)'),
      TextCellValue('Enrollment Status'),
      TextCellValue('Admission Date'),
    ]);

    // Write in batches to reduce peak memory usage for large datasets
    const batchSize = 1000;
    for (int i = 0; i < students.length; i += batchSize) {
      final end = (i + batchSize < students.length) ? i + batchSize : students.length;
      final batch = students.sublist(i, end);
      for (final s in batch) {
        sheet.appendRow([
          TextCellValue(s.studentId),
          TextCellValue(s.name),
          TextCellValue(s.rollNo),
          TextCellValue(s.batch),
          TextCellValue(''), // Batch ID - not stored in StudentModel
          TextCellValue(s.phone),
          TextCellValue(s.parentName),
          TextCellValue(s.parentPhone),
          DoubleCellValue(s.attendancePct),
          DoubleCellValue(s.feeDue),
          DoubleCellValue(s.feePaid),
          TextCellValue(s.status),
          TextCellValue(s.admissionDate.toIso8601String().split('T').first),
        ]);
      }
    }

    final encoded = excel.encode();
    return Uint8List.fromList(encoded ?? []);
  }

  /// Validates and imports students from an Excel parse result into the database
  /// using a transaction to ensure atomicity. Returns the count of successfully imported students.
  /// Throws on validation failure or database error.
  static Future<int> importStudents({
    required ExcelParseResult parseResult,
    required String instituteId,
    required SQLiteService dbService,
    required List<BatchModel> availableBatches,
  }) async {
    // Filter only valid, selected, non-duplicate rows
    final validRows = parseResult.rows
        .where((r) => r.isValid && r.isSelected && !r.isDuplicate)
        .toList();

    if (validRows.isEmpty) {
      return 0;
    }

    // Pre-validate: ensure all batches exist
    final batchNames = availableBatches.map((b) => b.name.trim().toLowerCase()).toSet();
    for (final row in validRows) {
      if (!batchNames.contains(row.rawBatch.trim().toLowerCase())) {
        throw ArgumentError('Batch "${row.rawBatch}" does not exist in the institute');
      }
    }

    // Pre-validate: check roll number uniqueness within the import
    final rollBatchKeys = <String>{};
    for (final row in validRows) {
      final key = '${row.rawBatch.trim().toLowerCase()}:${row.rawRollNo.trim().toLowerCase()}';
      if (rollBatchKeys.contains(key)) {
        throw ArgumentError('Duplicate roll number "${row.rawRollNo}" in batch "${row.rawBatch}" within import');
      }
      rollBatchKeys.add(key);
    }

    // Transactional import
    final db = await dbService.database;
    int importedCount = 0;
    await db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final row in validRows) {
        final studentId = 'STU-${DateTime.now().millisecondsSinceEpoch}-$importedCount';
        final stdId = 'STD-${(importedCount + 1).toString().padLeft(3, '0')}';
        
        final data = {
          'id': studentId,
          'instituteId': instituteId,
          'studentId': stdId,
          'name': row.rawName.trim(),
          'batch': row.rawBatch.trim(),
          'rollNo': row.rawRollNo.trim(),
          'phone': row.rawPhone.trim(),
          'parentName': row.rawParentName.trim(),
          'parentPhone': row.rawParentPhone.trim(),
          'attendancePct': 100.0,
          'feeDue': 0.0,
          'feePaid': 0.0,
          'status': row.rawStatus.trim().isNotEmpty
              ? (row.rawStatus.trim().toLowerCase() == 'inactive'
                  ? 'Inactive'
                  : (row.rawStatus.trim().toLowerCase() == 'alumni' ? 'Alumni' : 'Active'))
              : 'Active',
          'admissionDate': DateTime.now().millisecondsSinceEpoch,
          'attendanceToday': 'Present',
          'avatarUrl': '👨‍🎓',
          'recentRank': '-',
          'syncStatus': 0,
          'lastModified': now,
        };

        await txn.insert('Students', data);
        
        // Update batch enrolled count if active
        if (data['status'] == 'Active') {
          final batchName = row.rawBatch.trim();
          await txn.rawUpdate(
            'UPDATE Batches SET enrolled = enrolled + 1, syncStatus = 0, lastModified = ? WHERE LOWER(name) = ? AND instituteId = ?',
            [now, batchName.toLowerCase(), instituteId],
          );
        }
        importedCount++;
      }
    });

    return importedCount;
  }
}

