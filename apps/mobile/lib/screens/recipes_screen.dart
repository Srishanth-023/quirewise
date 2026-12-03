import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../models/mobile_models.dart';
import '../state/app_providers.dart';
import '../theme/ink_paper_theme.dart';
import 'tool_execution_screen.dart';

class RecipesScreen extends ConsumerStatefulWidget {
  const RecipesScreen({super.key});

  @override
  ConsumerState<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends ConsumerState<RecipesScreen> {
  bool _running = false;
  ExecutionJob? _lastJob;
  String? _error;

  static const _middleTools = [
    ('sanitize', 'Sanitize Metadata & Actions'),
    ('compress', 'Compress File Size'),
    ('remove-annotations', 'Remove Annotations'),
    ('flatten', 'Flatten Forms & Marks'),
    ('grayscale', 'Convert to Grayscale'),
    ('page-numbers', 'Add Page Numbers'),
    ('watermark', 'Add Draft Watermark'),
    ('rotate', 'Rotate 90 deg'),
  ];

  Future<void> _showCreateDialog() async {
    final created = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _CreateRecipeDialog(
        middleTools: _middleTools,
        defaultStepOptions: _defaultStepOptions,
      ),
    );

    if (created != null) {
      try {
        await ref.read(appControllerProvider.notifier).saveRecipe(created);
      } catch (e) {
        if (mounted) setState(() => _error = e.toString());
      }
    }
  }

  Map<String, dynamic> _defaultStepOptions(String toolId) {
    if (toolId == 'watermark') {
      return {'tool': 'watermark', 'text': 'CONFIDENTIAL'};
    }
    if (toolId == 'rotate') {
      return {'tool': 'rotate', 'pages': 'all', 'angle': '90'};
    }
    return {'tool': toolId};
  }

  Future<void> _runRecipe(Map<String, dynamic> recipe) async {
    final controller = ref.read(appControllerProvider.notifier);
    var doc = ref.read(appControllerProvider).selectedDoc;
    if (doc == null || !doc.isPdf) {
      final picked = await controller.pickAndAddDocuments(allowMultiple: false);
      if (picked.isEmpty) return;
      doc = picked.first;
    }
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final job = await controller.runRecipe(recipe, doc);
      if (!mounted) return;
      setState(() {
        _running = false;
        _lastJob = job;
        if (job.status == JobRunStatus.failed) {
          _error = '${job.errorCode ?? 'ERROR'}: ${job.errorMessage ?? ''}';
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _running = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final c = context.inkColors;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Automation Recipes'),
        actions: [
          IconButton(
            tooltip: 'New Recipe',
            icon: const Icon(Icons.add),
            onPressed: _showCreateDialog,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.accentSurface,
                border: Border.all(color: c.danger),
                borderRadius: BorderRadius.circular(InkPaperTheme.controlRadius),
              ),
              child: Text(_error!, style: TextStyle(color: c.danger)),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Active Input', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 6),
                  Text(
                    state.selectedDoc?.name ??
                        'No PDF selected (you will be prompted when running a recipe)',
                    style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (state.recipes.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(Icons.playlist_play, size: 38, color: c.textMuted),
                    const SizedBox(height: 10),
                    Text('No saved recipes yet', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 6),
                    Text(
                      'Chain multiple PDF operations (such as Sanitize -> Compress -> Watermark) into one reusable workflow.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: _showCreateDialog,
                      icon: const Icon(Icons.add),
                      label: const Text('Create Recipe'),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final r in state.recipes)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  title: Text(r['name']?.toString() ?? 'Recipe'),
                  subtitle: Text(
                    (r['steps'] as List<dynamic>? ?? const [])
                        .map((s) => (s is Map && s['options'] is Map)
                            ? (s['options']['tool'] ?? '')
                            : '')
                        .where((x) => x.toString().isNotEmpty)
                        .join(' -> '),
                    style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton.tonal(
                        onPressed: _running ? null : () => _runRecipe(r),
                        child: Text(_running ? '...' : 'Run'),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () {
                          final id = r['id']?.toString() ?? '';
                          if (id.isNotEmpty) controller.deleteRecipe(id);
                        },
                      ),
                    ],
                  ),
                ),
              ),
          if (_lastJob != null && _lastJob!.outputs.isNotEmpty) ...[
            const SizedBox(height: 16),
            StagedOutputsSection(
              job: _lastJob!,
              onChainOutput: (out) {
                context.push('/viewer?path=${Uri.encodeComponent(out.path)}');
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _CreateRecipeDialog extends StatefulWidget {
  const _CreateRecipeDialog({
    required this.middleTools,
    required this.defaultStepOptions,
  });

  final List<(String, String)> middleTools;
  final Map<String, dynamic> Function(String toolId) defaultStepOptions;

  @override
  State<_CreateRecipeDialog> createState() => _CreateRecipeDialogState();
}

class _CreateRecipeDialogState extends State<_CreateRecipeDialog> {
  final TextEditingController _nameCtrl = TextEditingController();
  final List<String> _selectedTools = ['sanitize', 'compress'];

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New Automation Recipe'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Recipe Name',
                hintText: 'e.g. Clean & Compress',
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Choose ordered steps:',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            for (final item in widget.middleTools)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(item.$2),
                value: _selectedTools.contains(item.$1),
                onChanged: (checked) {
                  setState(() {
                    if (checked == true) {
                      if (!_selectedTools.contains(item.$1)) {
                        _selectedTools.add(item.$1);
                      }
                    } else {
                      _selectedTools.remove(item.$1);
                    }
                  });
                },
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final title = _nameCtrl.text.trim();
            if (title.isEmpty || _selectedTools.isEmpty) return;
            Navigator.of(context).pop({
              'id': '',
              'name': title,
              'steps': _selectedTools
                  .map((id) => {'options': widget.defaultStepOptions(id)})
                  .toList(),
            });
          },
          child: const Text('Save Recipe'),
        ),
      ],
    );
  }
}
