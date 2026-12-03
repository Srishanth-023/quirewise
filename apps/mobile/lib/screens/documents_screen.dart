import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../models/mobile_models.dart';
import '../state/app_providers.dart';
import '../theme/ink_paper_theme.dart';

class DocumentsScreen extends ConsumerWidget {
  const DocumentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final c = context.inkColors;
    final theme = Theme.of(context);

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          floating: true,
          title: const Text('Documents'),
          actions: [
            TextButton.icon(
              onPressed: () => controller.pickAndAddDocuments(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Files'),
            ),
          ],
        ),
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: SliverList.list(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Staged Workspace (${state.workspaceDocs.length})',
                      style: theme.textTheme.titleMedium),
                  if (state.workspaceDocs.length > 1)
                    FilledButton.tonalIcon(
                      onPressed: () => context.push('/tool/merge'),
                      icon: const Icon(Icons.call_merge, size: 18),
                      label: const Text('Merge Queue'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (state.workspaceDocs.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(Icons.folder_open_outlined, size: 36, color: c.textMuted),
                        const SizedBox(height: 10),
                        Text(
                          'No PDFs in your active workspace',
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Select PDFs from your phone via Android Storage Access Framework. '
                          'Your originals remain untouched.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: () => controller.pickAndAddDocuments(),
                          icon: const Icon(Icons.file_open_outlined, size: 18),
                          label: const Text('Choose PDFs'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: state.workspaceDocs.length,
                  onReorderItem: controller.moveWorkspaceDoc,
                  itemBuilder: (context, index) {
                    final doc = state.workspaceDocs[index];
                    final selected = state.selectedDoc?.path == doc.path;
                    final r = doc.report;
                    final details = <String>[formatBytesCompact(doc.sizeBytes)];
                    if (r != null) {
                      details.add('${r.pageCount} pages');
                      if (r.locked) details.add('Encrypted');
                    }
                    return Card(
                      key: ValueKey(doc.path),
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(InkPaperTheme.cardRadius),
                        side: BorderSide(
                          color: selected ? c.accent : c.border,
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: ListTile(
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: Icon(Icons.drag_handle, color: c.textMuted),
                        ),
                        title: Text(
                          doc.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          details.join('  |  '),
                          style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
                        ),
                        trailing: PopupMenuButton<String>(
                          onSelected: (action) async {
                            if (action == 'view') {
                              controller.selectDocument(doc.path);
                              context.push(
                                '/viewer?path=${Uri.encodeComponent(doc.path)}',
                              );
                            } else if (action == 'rotate') {
                              controller.selectDocument(doc.path);
                              context.push('/tool/rotate');
                            } else if (action == 'remove') {
                              controller.removeDocument(doc.path);
                            }
                          },
                          itemBuilder: (ctx) => const [
                            PopupMenuItem(value: 'view', child: Text('View & Inspect')),
                            PopupMenuItem(value: 'rotate', child: Text('Rotate Pages')),
                            PopupMenuItem(value: 'remove', child: Text('Remove from Queue')),
                          ],
                        ),
                        onTap: () {
                          controller.selectDocument(doc.path);
                          context.push('/viewer?path=${Uri.encodeComponent(doc.path)}');
                        },
                      ),
                    );
                  },
                ),
              if (state.recentFiles.isNotEmpty) ...[
                const SizedBox(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Recent History', style: theme.textTheme.titleMedium),
                    TextButton(
                      onPressed: () => controller.clearRecentFiles(),
                      child: const Text('Clear'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < state.recentFiles.length; i++) ...[
                        ListTile(
                          leading: Icon(Icons.history, color: c.textMuted, size: 20),
                          title: Text(
                            state.recentFiles[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push(
                            '/viewer?path=${Uri.encodeComponent(state.recentFiles[i].path)}',
                          ),
                        ),
                        if (i < state.recentFiles.length - 1) const Divider(height: 1),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
