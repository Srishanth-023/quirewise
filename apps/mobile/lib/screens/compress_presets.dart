import 'package:flutter/material.dart';
import '../theme/ink_paper_theme.dart';

/// The three Compress presets, in plain language. Values match the domain
/// `CompressPreset` enum (kebab-case).
const _presets = <(String, String, String)>[
  ('less', 'Light', 'Best quality, for printing'),
  ('recommended', 'Balanced', 'Good for email and chat'),
  ('extreme', 'Smallest', 'Screen reading only'),
];

/// Radio-style rows for choosing how small Compress should make a file.
class CompressPresetPicker extends StatelessWidget {
  const CompressPresetPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.inkColors;
    final theme = Theme.of(context);
    return RadioGroup<String>(
      groupValue: value,
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How small?', style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          for (final p in _presets)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () => onChanged(p.$1),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 72),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    color: value == p.$1 ? c.accentSurface : null,
                    border: Border.all(
                      color: value == p.$1 ? c.accent : c.border,
                      width: 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Radio<String>(value: p.$1),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(p.$2, style: theme.textTheme.titleMedium),
                            Text(
                              p.$3,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: c.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                  ),
                ),
              ),
            ),
          Text(
            'The original stays untouched. The result is saved as a new file.',
            style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
          ),
        ],
      ),
    );
  }
}
