import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart' show Firebase;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/ui/app_dialogs.dart';
import '../../../core/ui/gradient_button.dart';
import '../../../core/validation/validators.dart';
import '../../../services/firebase_service.dart';
import '../../../state/app_state.dart';

/// Shared institute profile editor dialog reused across ProfilePage, SettingsScreen, and AppShell AppBar.
Future<void> showEditInstituteProfileDialog(
  BuildContext context,
  AppState state, {
  VoidCallback? onSaved,
}) async {
  final nameCtrl = TextEditingController(text: state.instituteName);
  final emailCtrl = TextEditingController(text: state.instituteEmail);
  final phoneCtrl = TextEditingController(text: '');
  final formKey = GlobalKey<FormState>();

  if (state.instituteId.isNotEmpty &&
      !state.instituteId.startsWith('mock-') &&
      Firebase.apps.isNotEmpty) {
    try {
      final profile = await FirebaseService.instance.getInstituteProfile(
        state.instituteId,
      );
      final cloudPhone = profile?['phone']?.toString().trim() ?? '';
      if (cloudPhone.isNotEmpty) phoneCtrl.text = cloudPhone;
    } catch (_) {}
  }

  if (!context.mounted) return;

  final result =
      await showDialog<({bool saved, bool cloudAttempted, bool cloudSynced})>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text('Edit Institute Profile'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Institute Name *',
                    prefixIcon: Icon(Icons.school_outlined),
                  ),
                  validator: (val) => Validators.required(
                    val,
                    fieldName: 'Institute name',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Institute Email *',
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                  validator: (val) => Validators.email(val, isRequired: true),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  maxLength: 10,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Contact Phone (Optional)',
                    counterText: '',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  validator: (val) => Validators.indianMobile(
                    val,
                    isRequired: false,
                    fieldName: 'contact phone',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            AppGradientButton(
              borderRadius: 10,
              minimumSize: const Size(80, 42),
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final newName = nameCtrl.text.trim();
                final newEmail = emailCtrl.text.trim();
                final newPhone = phoneCtrl.text.trim();

                User? user;
                try {
                  if (Firebase.apps.isNotEmpty) {
                    user = FirebaseAuth.instance.currentUser;
                  }
                } catch (_) {}

                final isMockUser = state.instituteId.startsWith('mock-');
                var cloudAttempted = false;
                var cloudSynced = false;

                if (user != null &&
                    !isMockUser &&
                    state.instituteId.isNotEmpty) {
                  cloudAttempted = true;
                  try {
                    await FirebaseService.instance.updateInstituteProfile(
                      instituteId: state.instituteId,
                      name: newName,
                      email: newEmail,
                      phone: newPhone.isNotEmpty ? newPhone : null,
                    );
                    cloudSynced = true;
                  } catch (_) {
                    cloudSynced = false;
                  }
                }

                state.updateInstituteProfile(name: newName, email: newEmail);
                if (ctx.mounted) {
                  Navigator.of(ctx).pop((
                    saved: true,
                    cloudAttempted: cloudAttempted,
                    cloudSynced: cloudSynced,
                  ));
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      );

  if (result != null && result.saved) {
    onSaved?.call();
    if (context.mounted) {
      await AppDialogs.showInfo(
        context,
        title: (!result.cloudAttempted || result.cloudSynced)
            ? 'Profile Updated'
            : 'Saved Locally',
        message: (!result.cloudAttempted || result.cloudSynced)
            ? 'Institute profile updated successfully.'
            : 'Updated locally. Cloud sync failed — retry when online.',
        tone: (!result.cloudAttempted || result.cloudSynced)
            ? AppDialogTone.success
            : AppDialogTone.warning,
      );
    }
  }
}
