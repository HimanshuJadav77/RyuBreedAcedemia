import 'dart:typed_data';
import 'package:excel/excel.dart';
import '../../../state/app_state.dart';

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
      feeDue: 0.0,
      feePaid: 0.0,
      status: cleanStatus,
      admissionDate: DateTime.now(),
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

      // Skip completely empty rows
      if (rawName.isEmpty &&
          rawRollNo.isEmpty &&
          rawBatch.isEmpty &&
          rawPhone.isEmpty &&
          rawParentName.isEmpty &&
          rawParentPhone.isEmpty) {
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

    // Header row
    sheet.appendRow([
      TextCellValue('Student Name'),
      TextCellValue('Roll Number'),
      TextCellValue('Batch'),
      TextCellValue('Student Phone'),
      TextCellValue('Parent Name'),
      TextCellValue('Parent Phone'),
      TextCellValue('Enrollment Status'),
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
    ]);

    final encoded = excel.encode();
    return Uint8List.fromList(encoded ?? []);
  }

  /// Exports the provided students list to an Excel workbook (.xlsx).
  static Uint8List exportStudentsToExcel(List<StudentModel> students) {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    final sheet = excel[defaultSheet];

    // Header row
    sheet.appendRow([
      TextCellValue('Student ID'),
      TextCellValue('Student Name'),
      TextCellValue('Roll Number'),
      TextCellValue('Batch'),
      TextCellValue('Phone'),
      TextCellValue('Parent Name'),
      TextCellValue('Parent Phone'),
      TextCellValue('Attendance %'),
      TextCellValue('Fee Due (INR)'),
      TextCellValue('Fee Paid (INR)'),
      TextCellValue('Enrollment Status'),
      TextCellValue('Admission Date'),
    ]);

    for (final s in students) {
      sheet.appendRow([
        TextCellValue(s.studentId),
        TextCellValue(s.name),
        TextCellValue(s.rollNo),
        TextCellValue(s.batch),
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

    final encoded = excel.encode();
    return Uint8List.fromList(encoded ?? []);
  }
}

