/// Canonical domain model representing an academic holiday or break.
class HolidayModel {
  final String id;
  final String name;
  final String date;
  final String type; // 'Festival', 'Break', 'Exam', 'Other'
  final String description;
  final bool isRecurring;

  HolidayModel({
    required this.id,
    required this.name,
    required this.date,
    required this.type,
    this.description = '',
    this.isRecurring = false,
  });

  HolidayModel copyWith({
    String? id,
    String? name,
    String? date,
    String? type,
    String? description,
    bool? isRecurring,
  }) {
    return HolidayModel(
      id: id ?? this.id,
      name: name ?? this.name,
      date: date ?? this.date,
      type: type ?? this.type,
      description: description ?? this.description,
      isRecurring: isRecurring ?? this.isRecurring,
    );
  }
}
