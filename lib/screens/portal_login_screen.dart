import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ryubreedacedemia/database/sqlite_service.dart';
import 'package:ryubreedacedemia/providers/app_providers.dart';
import 'package:ryubreedacedemia/routes/app_routes.dart';
import 'package:ryubreedacedemia/screens/parent_student_portal.dart';
import 'package:ryubreedacedemia/state/app_state.dart';
import 'package:ryubreedacedemia/theme/app_theme.dart';
import 'package:ryubreedacedemia/core/ui/app_dialogs.dart';
import 'package:ryubreedacedemia/core/ui/gradient_button.dart';
import 'package:ryubreedacedemia/core/validation/validators.dart';
import 'package:ryubreedacedemia/widgets/glass_container.dart';

class PortalLoginScreen extends ConsumerStatefulWidget {
  final AppState state;

  const PortalLoginScreen({super.key, required this.state});

  @override
  ConsumerState<PortalLoginScreen> createState() => _PortalLoginScreenState();
}

class _PortalLoginScreenState extends ConsumerState<PortalLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  String _selectedRole = 'student';
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _studentIdCtrl =
      TextEditingController(); // For parent: child's student ID
  bool _isLoading = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _studentIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final enteredName = _nameCtrl.text.trim();
      final enteredPhone = _phoneCtrl.text.trim();
      final enteredId = _studentIdCtrl.text.trim();

      var candidates =
          ref.read(studentsProvider).valueOrNull ?? widget.state.students;
      if (candidates.isEmpty) {
        try {
          candidates = await ref.read(studentsProvider.future);
        } catch (_) {}
      }
      if (candidates.isEmpty) {
        final rows = await SQLiteService().queryAll('Students');
        candidates = rows
            .map(
              (e) => StudentModel(
                id: e['id'] as String? ?? '',
                studentId: e['studentId'] as String? ?? '',
                name: e['name'] as String? ?? '',
                batch: e['batch'] as String? ?? '',
                rollNo: e['rollNo'] as String? ?? '',
                phone: e['phone'] as String? ?? '',
                parentName: e['parentName'] as String? ?? '',
                parentPhone: e['parentPhone'] as String? ?? '',
                attendancePct: (e['attendancePct'] as num? ?? 0).toDouble(),
                feeDue: (e['feeDue'] as num? ?? 0).toDouble(),
                feePaid: (e['feePaid'] as num? ?? 0).toDouble(),
                status: e['status'] as String? ?? 'Active',
                admissionDate: e['admissionDate'] != null
                    ? DateTime.fromMillisecondsSinceEpoch(
                        (e['admissionDate'] as num).toInt(),
                      )
                    : DateTime.now(),
                attendanceToday: e['attendanceToday'] as String? ?? 'Present',
                avatarUrl: e['avatarUrl'] as String? ?? '👨‍🎓',
                recentRank: e['recentRank'] as String? ?? '-',
              ),
            )
            .toList();
      }

      if (!mounted) return;

      if (candidates.isEmpty) {
        setState(() => _isLoading = false);
        await AppDialogs.showWarning(
          context,
          'No enrolled student data found on this device yet. Please sign in to the institute first.',
        );
        return;
      }

      final idLower = enteredId.toLowerCase();
      final nameLower = enteredName.toLowerCase();
      final matched = candidates.where((s) {
        final idMatch =
            s.studentId.trim().toLowerCase() == idLower ||
            s.id.trim().toLowerCase() == idLower ||
            s.rollNo.trim().toLowerCase() == idLower;
        if (!idMatch) return false;
        if (_selectedRole == 'student') {
          final nameMatch = s.name.trim().toLowerCase() == nameLower;
          final phoneMatch =
              enteredPhone.isEmpty || s.phone.trim() == enteredPhone;
          return nameMatch && phoneMatch;
        } else {
          final parentOrStudentNameMatch =
              s.parentName.trim().toLowerCase() == nameLower ||
              s.name.trim().toLowerCase() == nameLower;
          final phoneMatch =
              enteredPhone.isEmpty ||
              s.parentPhone.trim() == enteredPhone ||
              s.phone.trim() == enteredPhone;
          return parentOrStudentNameMatch && phoneMatch;
        }
      }).firstOrNull;

      if (matched == null) {
        setState(() => _isLoading = false);
        await AppDialogs.showError(
          context,
          'Could not verify Student ID and details. Please check with your institute.',
        );
        return;
      }

      final portalUser = PortalUser(
        id: 'portal_${matched.id}',
        name: enteredName,
        role: _selectedRole == 'student' ? UserRole.student : UserRole.parent,
        phone: enteredPhone.isNotEmpty ? enteredPhone : null,
        studentId: matched.studentId.isNotEmpty
            ? matched.studentId
            : matched.id,
      );

      widget.state.loginPortalUser(portalUser);
      setState(() => _isLoading = false);

      final router = GoRouter.maybeOf(context);
      if (router != null) {
        router.go(AppRoutes.portal);
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => ParentStudentPortal(state: widget.state),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        await AppDialogs.showError(context, 'Portal login error: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.state.isDarkMode;

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      appBar: AppBar(
        title: const Text('Parent / Student Portal'),
        backgroundColor: isDark
            ? AppColors.darkSurface
            : AppColors.lightSurface,
        foregroundColor: isDark
            ? AppColors.darkTextPrimary
            : AppColors.lightTextPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 20),
                    // Logo/Icon
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(
                          Icons.school_rounded,
                          size: 36,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Portal Access',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? AppColors.darkTextPrimary
                            : AppColors.lightTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Sign in as a Student or Parent to view attendance, fees, homework & tests',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.lightTextSecondary,
                      ),
                    ),
                    const SizedBox(height: 32),

                    // Role Selection
                    GlassContainer(
                      isDark: isDark,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'I am a...',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? AppColors.darkTextSecondary
                                  : AppColors.lightTextSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _RoleCard(
                                  icon: Icons.person_rounded,
                                  label: 'Student',
                                  subtitle:
                                      'View my homework, tests & attendance',
                                  isSelected: _selectedRole == 'student',
                                  onTap: () =>
                                      setState(() => _selectedRole = 'student'),
                                  isDark: isDark,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _RoleCard(
                                  icon: Icons.family_restroom_rounded,
                                  label: 'Parent',
                                  subtitle: 'Track my ward\'s progress & fees',
                                  isSelected: _selectedRole == 'parent',
                                  onTap: () =>
                                      setState(() => _selectedRole = 'parent'),
                                  isDark: isDark,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Name Field
                    GlassContainer(
                      isDark: isDark,
                      padding: const EdgeInsets.all(16),
                      child: TextFormField(
                        controller: _nameCtrl,
                        decoration: InputDecoration(
                          labelText: 'Full Name',
                          prefixIcon: const Icon(Icons.person_outline_rounded),
                          border: InputBorder.none,
                        ),
                        validator: (v) => v?.trim().isEmpty == true
                            ? 'Enter your name'
                            : null,
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Phone Field
                    GlassContainer(
                      isDark: isDark,
                      padding: const EdgeInsets.all(16),
                      child: TextFormField(
                        controller: _phoneCtrl,
                        decoration: InputDecoration(
                          labelText: 'Phone Number (Optional)',
                          prefixIcon: const Icon(Icons.phone_outlined),
                          border: InputBorder.none,
                        ),
                        keyboardType: TextInputType.phone,
                        validator: (val) => Validators.indianMobile(
                          val,
                          isRequired: false,
                          fieldName: 'phone number',
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Student ID Field (for both students and parents)
                    GlassContainer(
                      isDark: isDark,
                      padding: const EdgeInsets.all(16),
                      child: TextFormField(
                        controller: _studentIdCtrl,
                        decoration: InputDecoration(
                          labelText: _selectedRole == 'parent'
                              ? 'Child\'s Student ID or Roll No (e.g., STD-001)'
                              : 'Your Student ID or Roll No (e.g., STD-001)',
                          prefixIcon: const Icon(Icons.badge_outlined),
                          border: InputBorder.none,
                        ),
                        validator: (v) => v?.trim().isEmpty == true
                            ? (_selectedRole == 'parent'
                                  ? 'Enter child\'s Student ID'
                                  : 'Enter your Student ID')
                            : null,
                      ),
                    ),
                    const SizedBox(height: 28),

                    // Login Button
                    AppGradientButton(
                      expand: true,
                      borderRadius: 12,
                      minimumSize: const Size.fromHeight(48),
                      onPressed: _isLoading ? null : _handleLogin,
                      child: _isLoading
                          ? const SizedBox(
                              height: 24,
                              width: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Enter Portal',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                    const SizedBox(height: 16),

                    // Enrolled credentials hint
                    Center(
                      child: Text(
                        'Enter your enrolled name and Student ID from the institute admin',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark
                              ? AppColors.darkTextMuted
                              : AppColors.lightTextMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  final bool isSelected;
  final VoidCallback onTap;
  final bool isDark;

  const _RoleCard({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.isSelected,
    required this.onTap,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.accent.withValues(alpha: 0.15)
              : (isDark ? AppColors.darkSurface : AppColors.lightSurface),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? AppColors.accent
                : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.accent.withValues(alpha: 0.2)
                    : (isDark
                          ? AppColors.darkSurfaceHover
                          : AppColors.lightSurfaceHover),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 28,
                color: isSelected
                    ? AppColors.accent
                    : (isDark
                          ? AppColors.darkTextSecondary
                          : AppColors.lightTextSecondary),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: isSelected
                    ? AppColors.accent
                    : (isDark
                          ? AppColors.darkTextPrimary
                          : AppColors.lightTextPrimary),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10,
                color: isDark
                    ? AppColors.darkTextMuted
                    : AppColors.lightTextMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
