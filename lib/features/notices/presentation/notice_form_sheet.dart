import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../providers/app_providers.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';

/// Clean Material 3 Modal Bottom Sheet for broadcasting and editing Notices.
/// Google Classroom simplicity: Clear fields, audience targeting, urgent flag, validation.
class NoticeFormSheet extends ConsumerStatefulWidget {
  final NoticeModel? noticeToEdit;

  const NoticeFormSheet({
    super.key,
    this.noticeToEdit,
  });

  static Future<void> show(
    BuildContext context, {
    NoticeModel? noticeToEdit,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => NoticeFormSheet(noticeToEdit: noticeToEdit),
    );
  }

  @override
  ConsumerState<NoticeFormSheet> createState() => _NoticeFormSheetState();
}

class _NoticeFormSheetState extends ConsumerState<NoticeFormSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _titleController;
  late final TextEditingController _messageController;
  String _selectedTarget = 'all';
  String _selectedType = 'announcement';
  bool _isUrgent = false;
  bool _isSaving = false;

  bool get isEditing => widget.noticeToEdit != null;

  @override
  void initState() {
    super.initState();
    final n = widget.noticeToEdit;
    _titleController = TextEditingController(text: n?.title ?? '');
    _messageController = TextEditingController(text: n?.message ?? '');
    _selectedTarget = n?.target.isNotEmpty == true ? n!.target : 'all';
    _selectedType = n?.type.isNotEmpty == true ? n!.type : 'announcement';
    _isUrgent = n?.isUrgent ?? false;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final title = _titleController.text.trim();
      final message = _messageController.text.trim();
      final currentDate = DateFormat('yyyy-MM-dd').format(DateTime.now());

      if (isEditing) {
        final existing = widget.noticeToEdit!;
        final updated = existing.copyWith(
          title: title,
          message: message,
          target: _selectedTarget,
          type: _selectedType,
          isUrgent: _isUrgent,
        );
        await ref.read(noticesProvider.notifier).updateNotice(updated);
      } else {
        final newNotice = NoticeModel(
          id: 'not_${DateTime.now().millisecondsSinceEpoch}',
          title: title,
          message: message,
          date: currentDate,
          target: _selectedTarget,
          isUrgent: _isUrgent,
          type: _selectedType,
          attachments: [],
          isPublished: true,
          readBy: {},
        );
        await ref.read(noticesProvider.notifier).addNotice(newNotice);
      }

      if (mounted) {
        final hostContext = Navigator.of(context).context;
        Navigator.pop(context);
        if (hostContext.mounted) {
          await AppDialogs.showSuccess(
            hostContext,
            isEditing ? 'Notice updated successfully.' : 'Notice broadcasted successfully.',
            title: isEditing ? 'Notice Updated' : 'Notice Published',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        await AppDialogs.showError(
          context,
          'Failed to publish notice: $e',
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? AppColors.darkSurface : Colors.white;
    final textPrimary = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    final batchesAsync = ref.watch(batchesProvider);
    final batchesList = batchesAsync.value ?? [];

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _isUrgent
                          ? AppColors.error.withValues(alpha: 0.1)
                          : AppColors.accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      _isUrgent ? Icons.priority_high : Icons.campaign_outlined,
                      color: _isUrgent ? AppColors.error : AppColors.accent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isEditing ? 'Edit Notice' : 'Broadcast Notice',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Notice Title Field
              TextFormField(
                controller: _titleController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Notice Title *',
                  hintText: 'e.g., Parent-Teacher Meeting on Friday',
                  prefixIcon: Icon(Icons.title, size: 20),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Title is required';
                  }
                  if (val.trim().length < 3) {
                    return 'Must be at least 3 characters';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Target Audience Dropdown
              DropdownButtonFormField<String>(
                initialValue: _selectedTarget,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Target Audience *',
                  prefixIcon: Icon(Icons.group_outlined, size: 20),
                ),
                items: [
                  const DropdownMenuItem(
                    value: 'all',
                    child: Text(
                      'All Students & Parents',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ...batchesList.map((batch) {
                    return DropdownMenuItem(
                      value: 'batch:${batch.name}',
                      child: Text(
                        'Batch: ${batch.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _selectedTarget = val);
                },
              ),
              const SizedBox(height: 14),

              // Notice Type Dropdown
              DropdownButtonFormField<String>(
                initialValue: _selectedType,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Notice Type',
                  prefixIcon: Icon(Icons.category_outlined, size: 20),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'announcement',
                    child: Text(
                      'General Announcement',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'circular',
                    child: Text(
                      'Official Circular',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'important',
                    child: Text(
                      'Important / Academic Notice',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _selectedType = val);
                },
              ),
              const SizedBox(height: 14),

              // Message Body
              TextFormField(
                controller: _messageController,
                minLines: 3,
                maxLines: 6,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Notice Message *',
                  hintText: 'Enter full notice text, details, timings, instructions...',
                  alignLabelWithHint: true,
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Message content is required';
                  }
                  if (val.trim().length < 5) {
                    return 'Message must be at least 5 characters';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),

              // Urgent Switch
              Container(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: _isUrgent ? AppColors.error.withValues(alpha: 0.5) : borderColor,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  color: _isUrgent ? AppColors.error.withValues(alpha: 0.05) : Colors.transparent,
                ),
                child: Material(
                  color: Colors.transparent,
                  child: SwitchListTile(
                    title: Text(
                      'Mark as Urgent',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: _isUrgent ? AppColors.error : textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      'Flags this notice with high priority in student stream',
                      style: TextStyle(fontSize: 12, color: textSecondary),
                    ),
                    value: _isUrgent,
                    activeThumbColor: AppColors.error,
                    onChanged: (val) => setState(() => _isUrgent = val),
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // Actions
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isSaving ? null : () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AppGradientButton(
                      expand: true,
                      borderRadius: 10,
                      solidColor: _isUrgent ? AppColors.error : null,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      onPressed: _isSaving ? null : _handleSave,
                      child: _isSaving
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(isEditing ? 'Save Changes' : 'Broadcast Notice'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
