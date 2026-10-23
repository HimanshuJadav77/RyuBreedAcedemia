import 'package:flutter/material.dart';

/// Canonical domain model representing a classroom batch.
class BatchModel {
  final String id;
  final String name;
  final String subject;
  final String time;
  final String room;
  final int capacity;
  final int enrolled;
  final String teacher;
  final Color badgeColor;

  BatchModel({
    required this.id,
    required this.name,
    required this.subject,
    required this.time,
    required this.room,
    required this.capacity,
    required this.enrolled,
    required this.teacher,
    required this.badgeColor,
  });

  BatchModel copyWith({
    String? id,
    String? name,
    String? subject,
    String? time,
    String? room,
    int? capacity,
    int? enrolled,
    String? teacher,
    Color? badgeColor,
  }) {
    return BatchModel(
      id: id ?? this.id,
      name: name ?? this.name,
      subject: subject ?? this.subject,
      time: time ?? this.time,
      room: room ?? this.room,
      capacity: capacity ?? this.capacity,
      enrolled: enrolled ?? this.enrolled,
      teacher: teacher ?? this.teacher,
      badgeColor: badgeColor ?? this.badgeColor,
    );
  }
}
