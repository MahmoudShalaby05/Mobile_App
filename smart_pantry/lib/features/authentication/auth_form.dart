import 'package:flutter/material.dart';

import '../../theme/pantry_theme.dart';
import '../../widgets/smart_pantry_mark.dart';

String? validateEmail(String? value) {
  final email = value?.trim() ?? '';
  if (email.isEmpty) return 'Enter your email address.';
  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
    return 'Enter a valid email address.';
  }
  return null;
}

String? requirePassword(String? value) =>
    value == null || value.trim().isEmpty ? 'Enter your password.' : null;

class AuthForm extends StatefulWidget {
  const AuthForm({
    required this.heading,
    required this.description,
    required this.actionLabel,
    required this.pendingLabel,
    required this.onSubmit,
    required this.buildFields,
    this.prompt,
    required this.linkLabel,
    required this.onLinkPressed,
    super.key,
  });

  final String heading;
  final String description;
  final String actionLabel;
  final String pendingLabel;
  final Future<String?> Function() onSubmit;
  final List<Widget> Function(VoidCallback submit, bool submitting) buildFields;
  final String? prompt;
  final String linkLabel;
  final VoidCallback onLinkPressed;

  @override
  State<AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends State<AuthForm> {
  final _formKey = GlobalKey<FormState>();
  bool _submitting = false;
  String? _error;

  Future<void> _submit() async {
    if (_submitting) return;
    final invalidFields = _formKey.currentState!.validateGranularly();
    if (invalidFields.isNotEmpty) {
      final field = invalidFields.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (field.mounted) {
          Scrollable.ensureVisible(field.context, alignment: 0.15);
        }
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });

    String? error;
    try {
      error = await widget.onSubmit();
    } catch (_) {
      error = 'Something went wrong. Please try again.';
    }
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_submitting,
    child: Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 36).clamp(
                  0.0,
                  double.infinity,
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: AutofillGroup(
                    onDisposeAction: AutofillContextAction.cancel,
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Row(
                            children: [
                              SmartPantryMark(size: 36),
                              SizedBox(width: 12),
                              Flexible(
                                child: Text(
                                  'Smart Pantry',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          Semantics(
                            header: true,
                            child: Text(
                              widget.heading,
                              style: editorial.copyWith(fontSize: 32),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            widget.description,
                            style: Theme.of(context).textTheme.bodyLarge
                                ?.copyWith(color: leaf),
                          ),
                          const SizedBox(height: 20),
                          ...widget.buildFields(_submit, _submitting),
                          if (_error case final error?) ...[
                            const SizedBox(height: 12),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                error,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: _submitting ? null : _submit,
                            child: _submitting
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Flexible(
                                        child: Text(widget.pendingLabel),
                                      ),
                                    ],
                                  )
                                : Text(widget.actionLabel),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 4,
                            children: [
                              if (widget.prompt case final prompt?)
                                Text(prompt),
                              TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(48, 48),
                                ),
                                onPressed: _submitting
                                    ? null
                                    : widget.onLinkPressed,
                                child: Text(widget.linkLabel),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class AuthEmailField extends StatelessWidget {
  const AuthEmailField({
    required this.controller,
    required this.enabled,
    required this.autofillHint,
    this.onSubmitted,
    this.focusNode,
    this.nextFocus,
    super.key,
  });

  final TextEditingController controller;
  final bool enabled;
  final String autofillHint;
  final VoidCallback? onSubmitted;
  final FocusNode? focusNode;
  final FocusNode? nextFocus;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    focusNode: focusNode,
    onEditingComplete: nextFocus?.requestFocus,
    enabled: enabled,
    keyboardType: TextInputType.emailAddress,
    textInputAction: onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    autofillHints: [autofillHint],
    autocorrect: false,
    enableSuggestions: false,
    onFieldSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
    validator: validateEmail,
    decoration: const InputDecoration(labelText: 'Email', errorMaxLines: 3),
  );
}

class AuthPasswordField extends StatefulWidget {
  const AuthPasswordField({
    required this.label,
    required this.controller,
    required this.validator,
    required this.enabled,
    this.autofillHint,
    this.onSubmitted,
    this.focusNode,
    this.nextFocus,
    super.key,
  });

  final String label;
  final TextEditingController controller;
  final FormFieldValidator<String> validator;
  final bool enabled;
  final String? autofillHint;
  final VoidCallback? onSubmitted;
  final FocusNode? focusNode;
  final FocusNode? nextFocus;

  @override
  State<AuthPasswordField> createState() => _AuthPasswordFieldState();
}

class _AuthPasswordFieldState extends State<AuthPasswordField> {
  bool _obscureText = true;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    focusNode: widget.focusNode,
    onEditingComplete: widget.nextFocus?.requestFocus,
    enabled: widget.enabled,
    obscureText: _obscureText,
    autocorrect: false,
    enableSuggestions: false,
    keyboardType: TextInputType.visiblePassword,
    autofillHints: widget.autofillHint == null ? null : [widget.autofillHint!],
    textInputAction: widget.onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    onFieldSubmitted: widget.onSubmitted == null
        ? null
        : (_) => widget.onSubmitted!(),
    validator: widget.validator,
    decoration: InputDecoration(
      labelText: widget.label,
      errorMaxLines: 3,
      suffixIcon: IconButton(
        tooltip:
            '${_obscureText ? 'Show' : 'Hide'} ${widget.label.toLowerCase()}',
        onPressed: widget.enabled
            ? () => setState(() => _obscureText = !_obscureText)
            : null,
        icon: Icon(
          _obscureText
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined,
        ),
      ),
    ),
  );
}
