import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../models/mobile_models.dart';
import '../state/app_providers.dart';
import '../theme/ink_paper_theme.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, required this.onNavigateTab});

  final ValueChanged<int> onNavigateTab;

  static const _quickToolIds = [
    'merge',
    'split-ranges',
    'rotate',
    'compress',
    'protect',
    'unlock',
    'extract-pages',
    'remove-pages',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final c = context.inkColors;
    final theme = Theme.of(context);

    final quickTools = <ToolEntry>[
      for (final id in _quickToolIds)
        for (final t in state.tools)
          if (t.id == id) t,
    ];

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          floating: true,
          title: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: c.accentSurface,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: c.accent, width: 1),
                ),
                child: Icon(Icons.menu_book_outlined, size: 16, color: c.accent),
              ),
              const SizedBox(width: 10),
              const Flexible(
                child: Text(
                  'Quirewise',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          actions: [
            Flexible(
              child: Container(
                margin: const EdgeInsets.only(right: 12),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: c.accentSurface,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: c.border, width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.shield_outlined, size: 14, color: c.accent),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        'Offline Sandbox',
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: c.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: SliverList.list(
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PRIVATE PDF WORKSPACE',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: c.accent,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Open, inspect, and transform PDFs locally',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Every parse and PDF write executes inside an isolated Android process '
                        'with zero telemetry and non-destructive output staging.',
                        style: theme.textTheme.bodyMedium?.copyWith(color: c.textMuted),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          FilledButton.icon(
                            onPressed: () async {
                              final picked = await controller.pickAndAddDocuments();
                              if (picked.isNotEmpty && context.mounted) {
                                context.push(
                                  '/viewer?path=${Uri.encodeComponent(picked.first.path)}',
                                );
                              }
                            },
                            icon: const Icon(Icons.file_open_outlined, size: 18),
                            label: const Text('Open PDF'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await controller.pickAndAddDocuments();
                              if (picked.length > 1 && context.mounted) {
                                context.push('/tool/merge');
                              } else if (picked.length == 1 && context.mounted) {
                                onNavigateTab(2);
                              }
                            },
                            icon: const Icon(Icons.add_to_photos_outlined, size: 18),
                            label: const Text('Queue Multiple'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              try {
                                final scan = await controller.capturePhotoAndAdd();
                                if (scan != null && context.mounted) {
                                  context.push('/tool/scan-to-pdf');
                                }
                              } catch (e) {
                                messenger.showSnackBar(
                                  SnackBar(content: Text(e.toString())),
                                );
                              }
                            },
                            icon: const Icon(Icons.document_scanner_outlined, size: 18),
                            label: const Text('Scan'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => context.push('/recipes'),
                            icon: const Icon(Icons.playlist_play, size: 18),
                            label: const Text('Recipes'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (state.workspaceDocs.isNotEmpty) ...[
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Active Workspace', style: theme.textTheme.titleMedium),
                    TextButton(
                      onPressed: () => onNavigateTab(2),
                      child: Text('Manage (${state.workspaceDocs.length})'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...state.workspaceDocs.take(3).map(
                      (doc) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _WorkspaceDocCard(doc: doc),
                      ),
                    ),
                if (state.selectedDoc?.report?.suggestions.isNotEmpty ?? false) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: state.selectedDoc!.report!.suggestions.map((toolId) {
                      return ActionChip(
                        avatar: Icon(Icons.auto_fix_high, size: 16, color: c.accent),
                        label: Text('Suggested: $toolId'),
                        onPressed: () => context.push('/tool/$toolId'),
                      );
                    }).toList(),
                  ),
                ],
              ],
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Quick Tools', style: theme.textTheme.titleMedium),
                  TextButton(
                    onPressed: () => onNavigateTab(1),
                    child: Text('All ${state.tools.length} Tools'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 190,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.55,
                ),
                itemCount: quickTools.length,
                itemBuilder: (context, index) {
                  final tool = quickTools[index];
                  return InkWell(
                    borderRadius: BorderRadius.circular(InkPaperTheme.cardRadius),
                    onTap: () => context.push('/tool/${tool.id}'),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(InkPaperTheme.cardRadius),
                        border: Border.all(color: c.border, width: 1),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Icon(
                            _iconForTool(tool.id),
                            color: c.accent,
                            size: 20,
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tool.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                tool.groupDisplayName,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: c.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              if (state.recentFiles.isNotEmpty) ...[
                const SizedBox(height: 22),
                Text('Recent Files', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                ...state.recentFiles.take(5).map((entry) {
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: Icon(Icons.description_outlined, color: c.textMuted),
                      title: Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push(
                        '/viewer?path=${Uri.encodeComponent(entry.path)}',
                      ),
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _WorkspaceDocCard extends StatelessWidget {
  const _WorkspaceDocCard({required this.doc});

  final PickedDocument doc;

  @override
  Widget build(BuildContext context) {
    final c = context.inkColors;
    final theme = Theme.of(context);
    final subtitleParts = <String>[formatBytesCompact(doc.sizeBytes)];
    final r = doc.report;
    if (r != null) {
      subtitleParts.add('${r.pageCount} pages');
      if (r.locked) subtitleParts.add('Locked');
      if (r.pdfVersion != null) subtitleParts.add('PDF ${r.pdfVersion}');
    }
    return Card(
      child: ListTile(
        leading: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: c.accentSurface,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Icon(
            (r?.locked ?? false) ? Icons.lock_outline : Icons.picture_as_pdf_outlined,
            color: c.accent,
            size: 20,
          ),
        ),
        title: Text(doc.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          subtitleParts.join('  |  '),
          style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
        ),
        trailing: IconButton(
          tooltip: 'Open in Viewer',
          icon: const Icon(Icons.visibility_outlined),
          onPressed: () =>
              context.push('/viewer?path=${Uri.encodeComponent(doc.path)}'),
        ),
        onTap: () =>
            context.push('/viewer?path=${Uri.encodeComponent(doc.path)}'),
      ),
    );
  }
}

IconData _iconForTool(String id) {
  return switch (id) {
    'merge' => Icons.call_merge,
    'split' => Icons.call_split,
    'rotate' => Icons.rotate_right,
    'compress' => Icons.compress,
    'protect' => Icons.lock_outline,
    'unlock' => Icons.lock_open_outlined,
    'extract-pages' => Icons.content_copy_outlined,
    'remove-pages' => Icons.delete_sweep_outlined,
    _ => Icons.build_outlined,
  };
}
