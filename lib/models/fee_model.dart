/// Fee payment status lifecycle states
/// Aligned with SQLite CHECK constraint: pending, completed, success, failed, refunded
enum FeePaymentStatus { pending, completed, success, failed, refunded }

/// Canonical domain model representing a batch fee structure template.
class FeeStructureModel {
  final String id;
  final String batchId;
  final String batchName;
  final double amount;
  final String frequency; // 'monthly', 'quarterly', 'yearly', 'one-time'
  final int dueDay; // Day of month when fee is due (1-31)
  final String description;
  final bool isActive;

  FeeStructureModel({
    required this.id,
    required this.batchId,
    required this.batchName,
    required this.amount,
    required this.frequency,
    required this.dueDay,
    required this.description,
    this.isActive = true,
  });

  FeeStructureModel copyWith({
    String? id,
    String? batchId,
    String? batchName,
    double? amount,
    String? frequency,
    int? dueDay,
    String? description,
    bool? isActive,
  }) {
    return FeeStructureModel(
      id: id ?? this.id,
      batchId: batchId ?? this.batchId,
      batchName: batchName ?? this.batchName,
      amount: amount ?? this.amount,
      frequency: frequency ?? this.frequency,
      dueDay: dueDay ?? this.dueDay,
      description: description ?? this.description,
      isActive: isActive ?? this.isActive,
    );
  }
}

/// Canonical domain model representing an individual fee transaction record.
class FeePaymentModel {
  final String id;
  final String studentId;
  final String studentName;
  final String batch;
  final double amount;
  final String paymentMethod; // 'Cash', 'Card', 'UPI', 'Bank Transfer', 'Razorpay'
  final String receiptNo;
  final DateTime paymentDate;
  final String notes;
  final String receiptUrl; // Local PDF path
  final FeePaymentStatus status;
  final String? gatewayTxnId; // Razorpay payment ID
  final String? razorpayOrderId;
  final String? razorpayPaymentId;

  FeePaymentModel({
    required this.id,
    required this.studentId,
    required this.studentName,
    required this.batch,
    required this.amount,
    required this.paymentMethod,
    required this.receiptNo,
    required this.paymentDate,
    this.notes = '',
    this.receiptUrl = '',
    this.status = FeePaymentStatus.pending,
    this.gatewayTxnId,
    this.razorpayOrderId,
    this.razorpayPaymentId,
  });

  FeePaymentModel copyWith({
    String? id,
    String? studentId,
    String? studentName,
    String? batch,
    double? amount,
    String? paymentMethod,
    String? receiptNo,
    DateTime? paymentDate,
    String? notes,
    String? receiptUrl,
    FeePaymentStatus? status,
    String? gatewayTxnId,
    String? razorpayOrderId,
    String? razorpayPaymentId,
  }) {
    return FeePaymentModel(
      id: id ?? this.id,
      studentId: studentId ?? this.studentId,
      studentName: studentName ?? this.studentName,
      batch: batch ?? this.batch,
      amount: amount ?? this.amount,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      receiptNo: receiptNo ?? this.receiptNo,
      paymentDate: paymentDate ?? this.paymentDate,
      notes: notes ?? this.notes,
      receiptUrl: receiptUrl ?? this.receiptUrl,
      status: status ?? this.status,
      gatewayTxnId: gatewayTxnId ?? this.gatewayTxnId,
      razorpayOrderId: razorpayOrderId ?? this.razorpayOrderId,
      razorpayPaymentId: razorpayPaymentId ?? this.razorpayPaymentId,
    );
  }
}
