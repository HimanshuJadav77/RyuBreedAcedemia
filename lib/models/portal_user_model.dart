import 'package:flutter/material.dart';

enum UserRole {
  admin(
    'Institute Admin',
    'Full Access & Owner Tools',
    Icons.admin_panel_settings_rounded,
  ),
  teacher('Faculty / Teacher', 'Classroom & Toolkit', Icons.school_rounded),
  student('Student', 'Homework, Tests & Attendance', Icons.person_rounded),
  parent(
    'Parent / Guardian',
    'Fee Status & Ward Tracking',
    Icons.family_restroom_rounded,
  );

  final String label;
  final String description;
  final IconData icon;
  const UserRole(this.label, this.description, this.icon);
}

class PortalUser {
  final String id;
  final String name;
  final UserRole role;
  final String? studentId; // For parent: linked student ID
  final String? phone;
  final String? email;

  PortalUser({
    required this.id,
    required this.name,
    required this.role,
    this.studentId,
    this.phone,
    this.email,
  });

  PortalUser copyWith({
    String? id,
    String? name,
    UserRole? role,
    String? studentId,
    String? phone,
    String? email,
  }) {
    return PortalUser(
      id: id ?? this.id,
      name: name ?? this.name,
      role: role ?? this.role,
      studentId: studentId ?? this.studentId,
      phone: phone ?? this.phone,
      email: email ?? this.email,
    );
  }
}
