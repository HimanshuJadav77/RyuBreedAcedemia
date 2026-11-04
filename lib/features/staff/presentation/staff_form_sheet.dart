import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/app_providers.dart';
import '../../../providers/app_state_provider.dart';
import '../../../state/app_state.dart';
import '../../../theme/app_theme.dart';
import '../../../core/subscription/subscription_provider.dart';
import '../../../core/subscription/subscription_guard_modal.dart';

/// Clean Material 3 Modal Bottom Sheet for Adding and Editing Staff Members.
/// Google Classroom simplicity: Clear inputs, role dropdown, batch chips, plan limit checks.
class StaffFormSheet extends ConsumerStatefulWidget {
  final StaffModel? staffToEdit;

  const StaffFormSheet({
    super.key,
    this.staffToEdit,
  });

  static Future<void> show(
    BuildContext context, {
    StaffModel? staffToEdit,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => StaffFormSheet(staffToEdit: staffToEdit),
    );
  }

  @override
  ConsumerState<StaffFormSheet> createState() => _StaffFormSheetState();
}

class _StaffFormSheetState extends ConsumerState<StaffFormSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _emailController;
  String _selectedRole = 'teacher';
  final List<String> _selectedBatchIds = [];
  bool _isSaving = false;

  bool get isEditing => widget.staffToEdit != null;

  @override
  void initState() {
    super.initState();
    final s = widget.staffToEdit;
    _nameController = TextEditingController(text: s?.name ?? '');
    _phoneController = TextEditingController(text: s?.phone ?? '');
    _emailController = TextEditingController(text: s?.email ?? '');
    _selectedRole = s?.role.isNotEmpty == true ? s!.role : 'teacher';
    if (s != null) {
      _selectedBatchIds.addAll(s.batchIds);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    final appState = ref.read(appStateProvider);
    final staffList = ref.read(staffProvider).value ?? [];

    // Subscription Limit Check when creating new staff
    if (!isEditing) {
      final sub = ref.read(subscriptionProvider);
      final currentCount = staffList.length;
      if (!sub.canAddStaff(currentCount)) {
        SubscriptionGuardModal.show(
          context,
          FeatureKey.cloudSync,
          customMessage: sub.isValid
              ? 'Your current plan (${sub.plan.title}) allows up to ${sub.maxStaff} staff members. Upgrade to add more staff.'
              : 'Your subscription or trial has expired. Subscribe to add new staff members.',
        );
        return;
      }

      final maxStaffAllowed = appState.maxStaff;
      if (staffList.length >= maxStaffAllowed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Staff limit reached (${staffList.length}/$maxStaffAllowed). Upgrade your plan to add more staff.'),
            backgroundColor: AppColors.error,
          ),
        );
        return;
      }
    }

    setState(() => _isSaving = true);

    try {
      final name = _nameController.text.trim();
      final phone = _phoneController.text.trim();
      final email = _emailController.text.trim();

      if (isEditing) {
        final existing = widget.staffToEdit!;
        final updated = existing.copyWith(
          name: name,
          phone: phone,
          email: email,
          role: _selectedRole,
          batchIds: List.from(_selectedBatchIds),
        );
        await ref.read(staffProvider.notifier).updateStaff(updated);
        await appState.updateStaff(updated);
      } else {
        final newStaff = StaffModel(
          id: 'st_${DateTime.now().millisecondsSinceEpoch}',
          name: name,
          phone: phone,
          email: email,
          role: _selectedRole,
          batchIds: List.from(_selectedBatchIds),
          isActive: true,
          createdAt: DateTime.now(),
        );
        await ref.read(staffProvider.notifier).addStaff(newStaff);
        await appState.addStaff(newStaff);
      }

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isEditing ? 'Staff updated successfully' : 'Staff member enrolled successfully'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save staff member: $e'),
            backgroundColor: AppColors.error,
          ),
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
                      color: AppColors.accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.badge_outlined, color: AppColors.accent, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isEditing ? 'Edit Staff Member' : 'Add Staff Member',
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

              // Staff Full Name
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Full Name *',
                  hintText: 'e.g., Dr. Rajesh Sharma',
                  prefixIcon: Icon(Icons.person_outline, size: 20),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Staff name is required';
                  }
                  if (val.trim().length < 2) {
                    return 'Must be at least 2 characters';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Role Dropdown
              DropdownButtonFormField<String>(
                initialValue: _selectedRole,
                decoration: const InputDecoration(
                  labelText: 'Staff Role *',
                  prefixIcon: Icon(Icons.work_outline, size: 20),
                ),
                items: const [
                  DropdownMenuItem(value: 'teacher', child: Text('Teacher / Faculty')),
                  DropdownMenuItem(value: 'admin', child: Text('Administrator')),
                  DropdownMenuItem(value: 'accountant', child: Text('Accountant / Finance')),
                  DropdownMenuItem(value: 'receptionist', child: Text('Receptionist / Front Desk')),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _selectedRole = val);
                },
              ),
              const SizedBox(height: 14),

              // Contact Phone
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Phone Number *',
                  hintText: 'e.g., 9876543210',
                  prefixIcon: Icon(Icons.phone_outlined, size: 20),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Phone number is required';
                  }
                  if (val.trim().length < 10) {
                    return 'Enter a valid 10-digit number';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Contact Email
              TextFormField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email Address *',
                  hintText: 'e.g., rajesh@academia.com',
                  prefixIcon: Icon(Icons.email_outlined, size: 20),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Email is required';
                  }
                  if (!val.contains('@') || !val.contains('.')) {
                    return 'Enter a valid email address';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),

              // Assigned Batches
              if (batchesList.isNotEmpty) ...[
                Text(
                  'Assigned Batches (Optional)',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textPrimary),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: batchesList.map((batch) {
                    final isSelected = _selectedBatchIds.contains(batch.name);
                    return FilterChip(
                      label: Text(batch.name),
                      selected: isSelected,
                      selectedColor: AppColors.accent.withValues(alpha: 0.15),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                        color: isSelected ? AppColors.accent : textSecondary,
                      ),
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _selectedBatchIds.add(batch.name);
                          } else {
                            _selectedBatchIds.remove(batch.name);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
              ],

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
                    child: FilledButton(
                      onPressed: _isSaving ? null : _handleSave,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: _isSaving
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(isEditing ? 'Save Changes' : 'Enroll Staff'),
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
