import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../theme/app_theme.dart';
import '../../../core/ui/empty_view.dart';
import '../../../core/ui/loading_view.dart';
import '../../../core/ui/error_view.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../core/subscription/subscription_feature_guard.dart';
import '../../../core/subscription/subscription_model.dart';
import 'timetable_form_sheet.dart';
import 'holiday_form_sheet.dart';

/// Clean Material 3 Scheduling & Timetable Screen.
/// Google Classroom simplicity: Weekly lecture timetable by day and batch,
/// conflict detection for classrooms and teachers, and academic holiday calendar.
class SchedulingScreen extends ConsumerStatefulWidget {
  const SchedulingScreen({super.key});

  @override
  ConsumerState<SchedulingScreen> createState() => _SchedulingScreenState();
}

class _SchedulingScreenState extends ConsumerState<SchedulingScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  String _selectedDay = 'Monday';
  String? _selectedBatchFilter; // null means 'all'

  static const List<String> _days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        setState(() {});
      }
    });

    // Auto-select today's day of the week
    final todayWeekday = DateTime.now().weekday;
    if (todayWeekday >= 1 && todayWeekday <= 7) {
      _selectedDay = _days[todayWeekday - 1];
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  /// Checks if a slot has a conflict with another slot on the same day.
  List<String> _detectConflicts(TimetableSlotModel slot, List<TimetableSlotModel> allSlots) {
    final conflicts = <String>[];
    for (final other in allSlots) {
      if (other.id == slot.id) continue;
      if (other.dayOfWeek != slot.dayOfWeek) continue;

      // Check time overlap
      final timeMatches = other.startTime.toLowerCase() == slot.startTime.toLowerCase() ||
          other.endTime.toLowerCase() == slot.endTime.toLowerCase();

      if (timeMatches) {
        if (slot.room.isNotEmpty && other.room.toLowerCase() == slot.room.toLowerCase()) {
          final roomLabel = slot.room.toLowerCase().startsWith('room') ? slot.room : 'Room ${slot.room}';
          conflicts.add('$roomLabel conflict with ${other.batchName}');
        }
        final teacherMatches = (slot.teacherId != null &&
                other.teacherId != null &&
                slot.teacherId == other.teacherId) ||
            (slot.teacherName.isNotEmpty &&
                other.teacherName.toLowerCase() == slot.teacherName.toLowerCase());
        if (teacherMatches) {
          conflicts.add('${slot.teacherName} assigned to ${other.batchName}');
        }
      }
    }
    return conflicts;
  }

  Future<void> _confirmDeleteSlot(BuildContext context, TimetableSlotModel slot) async {
    if (!SubscriptionFeatureGuard.protectScreen(
      context,
      ref,
      AppScreenKey.scheduling,
      () {},
    )) {
      return;
    }
    final confirmed = await AppDialogs.showConfirm(
      context,
      title: 'Remove Class Slot?',
      message: 'Remove "${slot.subject}" for ${slot.batchName} on ${slot.dayOfWeek}?',
      confirmLabel: 'Remove',
      isDestructive: true,
    );

    if (confirmed) {
      await ref.read(timetableProvider.notifier).deleteSlot(slot.id);
      if (context.mounted) {
        await AppDialogs.showSuccess(
          context,
          'Class slot removed.',
          title: 'Slot Removed',
        );
      }
    }
  }

  Future<void> _confirmDeleteHoliday(BuildContext context, String id, String name) async {
    if (!SubscriptionFeatureGuard.protectScreen(
      context,
      ref,
      AppScreenKey.scheduling,
      () {},
    )) {
      return;
    }
    final confirmed = await AppDialogs.showConfirm(
      context,
      title: 'Remove Holiday?',
      message: 'Remove "$name" from the academic calendar?',
      confirmLabel: 'Remove',
      isDestructive: true,
    );

    if (confirmed) {
      await ref.read(holidaysProvider.notifier).deleteHoliday(id);
      if (context.mounted) {
        await AppDialogs.showSuccess(
          context,
          'Holiday removed.',
          title: 'Holiday Removed',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      body: Column(
        children: [
          // Standard Material 3 TabBar
          Container(
            color: surfaceColor,
            child: Column(
              children: [
                TabBar(
                  controller: _tabController,
                  indicatorColor: AppColors.accent,
                  indicatorWeight: 3,
                  labelColor: AppColors.accent,
                  unselectedLabelColor: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                  labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
                  tabs: const [
                    Tab(
                      icon: Icon(Icons.calendar_view_week_outlined, size: 20),
                      text: 'Timetable',
                    ),
                    Tab(
                      icon: Icon(Icons.celebration_outlined, size: 20),
                      text: 'Holidays',
                    ),
                  ],
                ),
                Divider(height: 1, thickness: 1, color: borderColor),
              ],
            ),
          ),

          // Tab View Content
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildTimetableTab(isDark),
                _buildHolidaysTab(isDark),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: AppGradientFab(
        heroTag: null,
        onPressed: () {
          SubscriptionFeatureGuard.protectScreen(
            context,
            ref,
            AppScreenKey.scheduling,
            () {
              if (_tabController.index == 0) {
                TimetableFormSheet.show(context, initialDay: _selectedDay);
              } else {
                HolidayFormSheet.show(context);
              }
            },
          );
        },
        icon: Icon(_tabController.index == 0 ? Icons.add_alarm_outlined : Icons.add_circle_outline),
        label: Text(_tabController.index == 0 ? '+ Add Class' : '+ Add Holiday'),
      ),
    );
  }

  Widget _buildTimetableTab(bool isDark) {
    final surfaceColor = isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final batchesAsync = ref.watch(batchesProvider);
    final batches = batchesAsync.value ?? [];

    final timetableAsync = ref.watch(timetableProvider);

    return Column(
      children: [
        // Batch Dropdown Filter Header
        Container(
          color: surfaceColor,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              const Icon(Icons.groups_outlined, size: 20, color: AppColors.accent),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String?>(
                  initialValue: _selectedBatchFilter,
                  isDense: true,
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    labelText: 'Filter by Classroom Batch',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All Batches (Institute View)'),
                    ),
                    ...batches.map((b) => DropdownMenuItem<String?>(
                      value: b.id,
                      child: Text(b.name, overflow: TextOverflow.ellipsis),
                    )),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedBatchFilter = val);
                  },
                ),
              ),
            ],
          ),
        ),

        // Day Selector Horizontal Chip Bar
        Container(
          color: surfaceColor,
          height: 48,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                for (int index = 0; index < _days.length; index++) ...[
                  if (index > 0) const SizedBox(width: 8),
                  Builder(
                    builder: (context) {
                      final day = _days[index];
                      final isSelected = _selectedDay == day;
                      return ChoiceChip(
                        label: Text(day),
                        selected: isSelected,
                        selectedColor: AppColors.accent.withValues(alpha: 0.15),
                        backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
                        labelStyle: TextStyle(
                          color: isSelected ? AppColors.accent : textSecondary,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                          fontSize: 12,
                        ),
                        side: BorderSide(
                          color: isSelected ? AppColors.accent : borderColor,
                        ),
                        onSelected: (selected) {
                          if (selected) setState(() => _selectedDay = day);
                        },
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        Divider(height: 1, thickness: 1, color: borderColor),

        // Schedule Slots List
        Expanded(
          child: timetableAsync.when(
            loading: () => const LoadingView(message: 'Loading timetable...'),
            error: (err, _) => ErrorView(
              message: 'Failed to load timetable: $err',
              onRetry: () => ref.refresh(timetableProvider),
            ),
            data: (allSlots) {
              // Filter slots for selected day and batch
              var daySlots = allSlots.where((s) => s.dayOfWeek == _selectedDay).toList();
              if (_selectedBatchFilter != null) {
                daySlots = daySlots.where((s) => s.batchId == _selectedBatchFilter).toList();
              }

              if (daySlots.isEmpty) {
                return Center(
                  child: EmptyView(
                    icon: Icons.calendar_today_outlined,
                    title: 'No Classes on $_selectedDay',
                    subtitle: _selectedBatchFilter != null
                        ? 'No schedule for this batch. Tap below to add a class.'
                        : 'No lectures scheduled across the institute for $_selectedDay.',
                    actionLabel: '+ Add Class',
                    onAction: () => TimetableFormSheet.show(context, initialDay: _selectedDay),
                  ),
                );
              }

              return ListView.builder(
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  80 + MediaQuery.paddingOf(context).bottom,
                ),
                itemCount: daySlots.length,
                itemBuilder: (context, index) {
                  final slot = daySlots[index];
                  final conflicts = _detectConflicts(slot, allSlots);

                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: conflicts.isNotEmpty ? AppColors.warning : borderColor,
                        width: conflicts.isNotEmpty ? 1.5 : 1,
                      ),
                    ),
                    color: surfaceColor,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Time & Action Menu Header
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: AppColors.accent.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.access_time, size: 13, color: AppColors.accent),
                                    const SizedBox(width: 4),
                                    Text(
                                      '${slot.startTime} – ${slot.endTime}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  slot.batchName.isNotEmpty ? slot.batchName : 'Batch',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: textSecondary,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              PopupMenuButton<String>(
                                icon: Icon(Icons.more_vert, size: 18, color: textSecondary),
                                padding: EdgeInsets.zero,
                                onSelected: (action) {
                                  if (action == 'edit') {
                                    TimetableFormSheet.show(context, slotToEdit: slot);
                                  } else if (action == 'delete') {
                                    _confirmDeleteSlot(context, slot);
                                  }
                                },
                                itemBuilder: (ctx) => [
                                  const PopupMenuItem(
                                    value: 'edit',
                                    child: Row(
                                      children: [
                                        Icon(Icons.edit_outlined, size: 16),
                                        SizedBox(width: 8),
                                        Text('Edit Class Slot'),
                                      ],
                                    ),
                                  ),
                                  const PopupMenuItem(
                                    value: 'delete',
                                    child: Row(
                                      children: [
                                        Icon(Icons.delete_outline, size: 16, color: AppColors.error),
                                        SizedBox(width: 8),
                                        Text('Remove Slot', style: TextStyle(color: AppColors.error)),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),

                          // Subject Headline
                          Text(
                            slot.subject,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),

                          // Teacher & Classroom
                          Row(
                            children: [
                              if (slot.teacherName.isNotEmpty) ...[
                                const Icon(Icons.person_outline, size: 15, color: AppColors.accent),
                                const SizedBox(width: 4),
                                Text(
                                  slot.teacherName,
                                  style: TextStyle(fontSize: 12, color: textSecondary),
                                ),
                                const SizedBox(width: 14),
                              ],
                              if (slot.room.isNotEmpty) ...[
                                const Icon(Icons.meeting_room_outlined, size: 15, color: AppColors.accent),
                                const SizedBox(width: 4),
                                Text(
                                  slot.room,
                                  style: TextStyle(fontSize: 12, color: textSecondary),
                                ),
                              ],
                            ],
                          ),

                          // Conflict Warning Banner
                          if (conflicts.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: AppColors.warning.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.warning),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Schedule Conflict: ${conflicts.join(", ")}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.warning,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildHolidaysTab(bool isDark) {
    final surfaceColor = isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final holidaysAsync = ref.watch(holidaysProvider);

    return holidaysAsync.when(
      loading: () => const LoadingView(message: 'Loading holidays...'),
      error: (err, _) => ErrorView(
        message: 'Failed to load holidays: $err',
        onRetry: () => ref.refresh(holidaysProvider),
      ),
      data: (holidays) {
        if (holidays.isEmpty) {
          return Center(
            child: EmptyView(
              icon: Icons.celebration_outlined,
              title: 'No Holidays Configured',
              subtitle: 'Add upcoming festival breaks, exams, or national holidays to the institute calendar.',
              actionLabel: '+ Add Holiday',
              onAction: () => HolidayFormSheet.show(context),
            ),
          );
        }

        return ListView.builder(
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            80 + MediaQuery.paddingOf(context).bottom,
          ),
          itemCount: holidays.length,
          itemBuilder: (context, index) {
            final holiday = holidays[index];
            final holidayDate = DateTime.tryParse(holiday.date);
            final isPast = holidayDate != null && holidayDate.isBefore(DateTime.now());

            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: borderColor),
              ),
              color: surfaceColor,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    // Calendar Date Badge
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: isPast
                            ? AppColors.darkSurfaceHover
                            : AppColors.accent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Center(
                        child: Icon(
                          Icons.celebration_outlined,
                          color: isPast ? textSecondary : AppColors.accent,
                          size: 24,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),

                    // Holiday Info
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  holiday.name,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: textPrimary,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isPast
                                      ? textSecondary.withValues(alpha: 0.15)
                                      : AppColors.success.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  isPast ? 'PASSED' : 'UPCOMING',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
                                    color: isPast ? textSecondary : AppColors.success,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${holiday.type} • ${holiday.date}',
                            style: TextStyle(fontSize: 12, color: textSecondary),
                          ),
                          if (holiday.description.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              holiday.description,
                              style: TextStyle(fontSize: 11, color: textSecondary),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),

                    // Delete Action
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 20, color: AppColors.error),
                      onPressed: () => _confirmDeleteHoliday(context, holiday.id, holiday.name),
                      tooltip: 'Remove Holiday',
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
