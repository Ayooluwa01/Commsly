import 'package:commsly/features/providers/display_name_provider.dart';
import 'package:commsly/themes/app_palette.dart';
import 'package:commsly/themes/appText_styling.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Returns the saved display name, asking for one first if none is set.
/// Returns null if the user cancels.
Future<String?> ensureDisplayName(BuildContext context, WidgetRef ref) async {
  final saved = ref.read(displayNameProvider);
  if (saved != null) return saved;

  final name = await showDialog<String>(
    context: context,
    builder: (_) => const _DisplayNameDialog(),
  );

  if (name == null) return null;
  await ref.read(displayNameProvider.notifier).setName(name);
  return ref.read(displayNameProvider);
}

class _DisplayNameDialog extends StatefulWidget {
  const _DisplayNameDialog();

  @override
  State<_DisplayNameDialog> createState() => _DisplayNameDialogState();
}

class _DisplayNameDialogState extends State<_DisplayNameDialog> {
  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(_controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: const Text('What should people call you?'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your name is shown to everyone in the rooms you join. '
              'You can change it later in Settings.',
              style: AppTextStyling.bodySmall.copyWith(
                color: context.colors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _controller,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              maxLength: DisplayNameNotifier.maxLength,
              validator: DisplayNameNotifier.validate,
              onFieldSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: 'e.g. Tolu',
                filled: true,
                fillColor: context.colors.softBlue.withValues(alpha: 0.6),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Continue')),
      ],
    );
  }
}
