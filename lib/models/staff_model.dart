/// Canonical domain model representing an institute faculty or staff member.
class StaffModel {
  final String id;
  final String name;
  final String email;
  final String phone;
  final String role; // 'teacher', 'admin', 'accountant', 'receptionist'
  final List<String> batchIds; // Batches assigned to
  final bool isActive;
  final DateTime createdAt;
  final String? deviceId; // For multi-device tracking
  final DateTime? lastLoginAt;

  StaffModel({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    required this.batchIds,
    this.isActive = true,
    required this.createdAt,
    this.deviceId,
    this.lastLoginAt,
  });

  StaffModel copyWith({
    String? id,
    String? name,
    String? email,
    String? phone,
    String? role,
    List<String>? batchIds,
    bool? isActive,
    DateTime? createdAt,
    String? deviceId,
    DateTime? lastLoginAt,
  }) {
    return StaffModel(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      role: role ?? this.role,
      batchIds: batchIds ?? this.batchIds,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      deviceId: deviceId ?? this.deviceId,
      lastLoginAt: lastLoginAt ?? this.lastLoginAt,
    );
  }
}
