import 'package:data/utils/localize_south_african_phone.dart';
import 'package:email_validator/email_validator.dart';
import 'package:int_phone_text_field/int_phone_text_field.dart';
import 'package:loader_overlay/loader_overlay.dart';
import 'package:ui/src/core/extensions/context_alerts_ext.dart';
import 'package:ui/src/core/widgets/eesup_form_field.dart';
import 'package:ui/src/views/auth/register/cubit/register_cubit.dart';

import 'package:ui/src/views/auth/register/cubit/register_form.dart';
import 'package:ui/src/views/auth/register/ui/password_strength.dart';
import 'package:ui/src/core/extensions/sizedbox_ext.dart';
import 'package:ui/src/core/extensions/slide_in_animation_ext.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'email_and_phone_tab_container.dart';

class CredentialsForm extends StatefulWidget {
  const CredentialsForm({
    super.key,
    required this.form,
    required this.tabController,
  });
  final RegisterForm form;
  final TabController tabController;

  @override
  State<CredentialsForm> createState() => _CredentialsFormState();
}

class _CredentialsFormState extends State<CredentialsForm> {
  bool _isSubmitting = false;

  RegisterForm get form => widget.form;
  TabController get tabController => widget.tabController;

  /// Applies a change on top of the cubit's current state. [form] is only the
  /// copy from the last build, so building on it drops any field that changed
  /// since then (autofill, or several inputs landing before the next frame).
  void _update(RegisterForm Function(RegisterForm current) change) {
    final cubit = context.read<RegisterCubit>();
    cubit.updateForm(change(cubit.state));
  }

  Future<void> _handleNext() async {
    if (_isSubmitting) return;

    FocusScope.of(context).unfocus();

    // Validate what the cubit holds now, not the copy from the last build.
    final form = context.read<RegisterCubit>().state;

    final tempEmail = form.email?.trim() ?? '';
    final tempPhone = form.phone?.trim() ?? '';

    if (tempPhone.isEmpty && tempEmail.isEmpty) {
      context.snackBarError('Please provide your email or phone');
      return;
    }

    // A cell phone number is required for every registration. When the user
    // registers with a phone number that is the cell number; with an email
    // address they give one separately.
    final cell = form.cell;
    if (cell == null) {
      context.snackBarError('Please provide your cell phone number');
      return;
    }

    setState(() => _isSubmitting = true);

    if (tempEmail.isNotEmpty) {
      if (!EmailValidator.validate(tempEmail)) {
        setState(() => _isSubmitting = false);
        context.snackBarError('Invalid email address');
        return;
      }

      context.loaderOverlay.show();
      final results = await context.read<RegisterCubit>().emailExistsResult(
            tempEmail,
          );
      if (!mounted) return;
      context.loaderOverlay.hide();

      final shouldReturn = results.fold(
        (error) {
          context.snackBarError(error.message);
          return true;
        },
        (exists) {
          if (exists) {
            context.snackBarError(
              'This email address is already registered to another account',
            );
            return true;
          }
          return false;
        },
      );

      if (shouldReturn) {
        setState(() => _isSubmitting = false);
        return;
      }
    }

    if (tempPhone.isNotEmpty || cell.isNotEmpty) {
      context.loaderOverlay.show();
      final results = await context.read<RegisterCubit>().phoneExistsResult(
            tempPhone.isNotEmpty ? tempPhone : cell,
          );
      if (!mounted) return;
      context.loaderOverlay.hide();

      final shouldReturn = results.fold(
        (error) {
          context.snackBarError(error.message);
          return true;
        },
        (exists) {
          if (exists) {
            context.snackBarError(
              'This phone is already registered to another account',
            );
            return true;
          }
          return false;
        },
      );

      if (shouldReturn) {
        setState(() => _isSubmitting = false);
        return;
      }
    }

    final password = form.password ?? '';
    final confirm = form.retypedPassword ?? '';
    if (!PasswordRules.isValid(password, confirm)) {
      setState(() => _isSubmitting = false);
      context.snackBarError(PasswordRules.errorMessage(password, confirm));
      return;
    }

    setState(() => _isSubmitting = false);
    final next = tabController.index + 1;
    tabController.animateTo(next);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(left: 20, right: 20, top: 10, bottom: 400),
      children: [
        EmailAndPhoneTabContainer(
          onEmailChanged: (email) {
            _update(
              (current) => current.copyWith(email: email, phone: null),
            );
          },
          onPhoneChanged: (phone) {
            _update(
              (current) => current.copyWith(email: null, phone: phone),
            );
          },
        ).animate().slideIn(0),
        // Registering with an email address: the cell number is asked for
        // separately. With a phone number, that number is the cell number.
        if ((form.phone ?? '').trim().isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: _CellNumberField(
              onChanged: (cell) => _update(
                (current) => current.copyWith(cellNumber: cell),
              ),
            ),
          ).animate().slideIn(20),
        EESUpTextFormField(
          isPassword: true,
          label: 'Password',
          initialValue: form.password,
          onChanged: (value) {
            final v = value.isEmpty ? null : value;
            _update((current) => current.copyWith(password: v));
          },
          footer: PasswordRequirements(password: form.password ?? ''),
        ).animate().slideIn(50),
        EESUpTextFormField(
          isPassword: true,
          initialValue: form.retypedPassword,
          label: 'Confirm Password',
          onChanged: (value) {
            final v = value.isEmpty ? null : value;
            _update((current) => current.copyWith(retypedPassword: v));
          },
          footer: PasswordsMatchIndicator(
            password: form.password ?? '',
            confirmPassword: form.retypedPassword ?? '',
          ),
        ).animate().slideIn(150),
        30.sH,
        ElevatedButton(
          onPressed: _isSubmitting ? null : _handleNext,
          child: _isSubmitting
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Next'),
        ).animate().slideIn(200)
      ],
    );
  }
}

/// The required cell phone number shown when registering with an email.
class _CellNumberField extends StatelessWidget {
  const _CellNumberField({required this.onChanged});

  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            'Cell phone number',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        Container(
          key: const Key('cell_number_field'),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: Colors.grey.shade50,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.grey.shade300, width: .5),
          ),
          child: PhoneTextField(
            initialCountry: countries.firstWhere((e) => e.code == 'ZA'),
            onChanged: (value) => onChanged(localizeSAPhoneNumber(value)),
            decoration: const InputDecoration(
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ),
      ],
    );
  }
}
