import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../state/app_providers.dart';
import '../theme/ink_paper_theme.dart';

/// One choice inside a verb that covers several tools.
class _ToolChoice {
  const _ToolChoice(this.label, this.hint, this.toolId);
  final String label;
  final String hint;
  final String toolId;
}

/// Home: start from what the person wants to do, then pick the tool.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, required this.onNavigateTab});

  final ValueChanged<int> onNavigateTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final c = context.inkColors;
    final theme = Theme.of(context);

    final resumePath =
        state.selectedDoc?.path ??
        (state.recentFiles.isNotEmpty ? state.recentFiles.first.path : null);
    final resumeName =
        state.selectedDoc?.name ??
        (state.recentFiles.isNotEmpty ? state.recentFiles.first.name : null);
    final suggestions =
        state.selectedDoc?.report?.suggestions ?? const <String>[];

    Future<void> combine() async {
      var count = state.workspaceDocs.length;
      if (count < 2) {
        final picked = await controller.pickAndAddDocuments();
        count += picked.length;
      }
      if (context.mounted) context.push('/tool/merge');
    }

    Future<void> scan() async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        final scan = await controller.capturePhotoAndAdd();
        if (scan != null && context.mounted) context.push('/tool/scan-to-pdf');
      } catch (e) {
        messenger.showSnackBar(
          SnackBar(content: Text('Could not open the camera. $e')),
        );
      }
    }

    final verbs = <_Verb>[
      _Verb(
        'Combine PDFs',
        'Merge files into one document',
        Icons.call_merge,
        combine,
      ),
      _Verb(
        'Make a file smaller',
        'Compress for email or upload',
        Icons.compress,
        () => context.push('/tool/compress'),
      ),
      _Verb(
        'Split or pick pages',
        'Extract, remove or cut by range',
        Icons.call_split,
        () => _choose(context, 'Split or pick pages', const [
          _ToolChoice(
            'Split by range',
            'Cut at the pages you choose',
            'split-ranges',
          ),
          _ToolChoice(
            'Extract pages',
            'Save selected pages as a new file',
            'extract-pages',
          ),
          _ToolChoice(
            'Remove pages',
            'Delete pages, keep the original',
            'remove-pages',
          ),
        ]),
      ),
      _Verb(
        'Lock or unlock',
        'Add or remove a password',
        Icons.lock_outline,
        () => _choose(context, 'Lock or unlock', const [
          _ToolChoice('Protect', 'Lock with a password', 'protect'),
          _ToolChoice('Unlock', 'Remove a password you know', 'unlock'),
        ]),
      ),
      _Verb(
        'Scan paper',
        'Camera to PDF',
        Icons.document_scanner_outlined,
        scan,
      ),
      _Verb(
        'Rotate pages',
        'Turn pages 90, 180 or 270 degrees',
        Icons.rotate_right,
        () => context.push('/tool/rotate'),
      ),
      _Verb(
        'All ${state.tools.length} tools',
        'Browse everything, including convert',
        Icons.apps_outlined,
        () => onNavigateTab(1),
      ),
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Quirewise',
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final picked = await controller.pickAndAddDocuments();
                  if (picked.isNotEmpty && context.mounted) {
                    context.push(
                      '/viewer?path=${Uri.encodeComponent(picked.first.path)}',
                    );
                  }
                },
                child: const Text('Open PDF'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            children: [
              Semantics(
                header: true,
                child: Text(
                  'What do you\nwant to do?',
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.05,
                    letterSpacing: -1,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Works offline. Files stay on this phone.',
                style: theme.textTheme.bodyMedium?.copyWith(color: c.success),
              ),
              const SizedBox(height: 16),
              for (final v in verbs) _VerbRow(verb: v),
              Divider(color: c.border),
              TextButton(
                onPressed: () => context.push('/recipes'),
                style: TextButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  minimumSize: const Size.fromHeight(48),
                ),
                child: const Text('Run a saved recipe'),
              ),
            ],
          ),
        ),
        if (suggestions.isNotEmpty)
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: [
                for (final id in suggestions)
                  Padding(
                    padding: const EdgeInsets.only(right: 8, bottom: 8),
                    child: OutlinedButton(
                      onPressed: () => context.push('/tool/$id'),
                      child: Text(_label(state, id)),
                    ),
                  ),
              ],
            ),
          ),
        if (resumePath != null && resumeName != null)
          _ResumeBar(
            name: resumeName,
            onResume: () =>
                context.push('/viewer?path=${Uri.encodeComponent(resumePath)}'),
          ),
      ],
    );
  }

  static String _label(AppState state, String id) {
    for (final t in state.tools) {
      if (t.id == id) return t.displayName;
    }
    return id;
  }

  static Future<void> _choose(
    BuildContext context,
    String title,
    List<_ToolChoice> choices,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final c = sheetContext.inkColors;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                for (final ch in choices)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: 64,
                    title: Text(ch.label, style: theme.textTheme.titleMedium),
                    subtitle: Text(
                      ch.hint,
                      style: TextStyle(color: c.textMuted),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      context.push('/tool/${ch.toolId}');
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Verb {
  const _Verb(this.title, this.subtitle, this.icon, this.onTap);
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;
}

class _VerbRow extends StatelessWidget {
  const _VerbRow({required this.verb});

  final _Verb verb;

  @override
  Widget build(BuildContext context) {
    final c = context.inkColors;
    final theme = Theme.of(context);
    return InkWell(
      onTap: verb.onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 72),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.border, width: 1)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: c.controlBorder, width: 1),
              ),
              child: Icon(verb.icon, size: 22, color: c.accent),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    verb.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 19,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    verb.subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: c.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResumeBar extends StatelessWidget {
  const _ResumeBar({required this.name, required this.onResume});

  final String name;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final c = context.inkColors;
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: c.border, width: 1),
      ),
      child: Row(
        children: [
          Icon(Icons.description_outlined, color: c.textMuted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                Text(
                  'Pick up where you left off',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: c.textMuted,
                  ),
                ),
              ],
            ),
          ),
          FilledButton(onPressed: onResume, child: const Text('Resume')),
        ],
      ),
    );
  }
}
