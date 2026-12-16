import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../models/mobile_models.dart';
import '../state/app_providers.dart';
import '../theme/ink_paper_theme.dart';
import 'compress_presets.dart';

class ToolExecutionScreen extends ConsumerStatefulWidget {
  const ToolExecutionScreen({super.key, required this.toolId});

  final String toolId;

  @override
  ConsumerState<ToolExecutionScreen> createState() => _ToolExecutionScreenState();
}

class _ToolExecutionScreenState extends ConsumerState<ToolExecutionScreen> {
  final Map<String, dynamic> _options = {};
  final TextEditingController _pagesController = TextEditingController(text: 'all');
  final TextEditingController _unlockPwController = TextEditingController();
  final TextEditingController _userPwController = TextEditingController();
  final TextEditingController _ownerPwController = TextEditingController();

  bool _running = false;
  String? _validationError;
  ExecutionJob? _latestJob;
  String? _previewName;

  @override
  void initState() {
    super.initState();
    if (widget.toolId == 'remove-pages') {
      _pagesController.text = '1';
    } else if (widget.toolId == 'split-ranges') {
      _pagesController.text = '1-2,3-';
      _options['merge_into_one'] = false;
    } else if (widget.toolId == 'rotate') {
      _options['angle'] = '90';
      _options['pages'] = 'all';
    } else if (widget.toolId == 'extract-pages') {
      _options['one_file'] = true;
    } else if (widget.toolId == 'compress') {
      _options['preset'] = 'recommended';
    }
    Future.microtask(_refreshPreview);
  }

  @override
  void dispose() {
    _pagesController.dispose();
    _unlockPwController.dispose();
    _userPwController.dispose();
    _ownerPwController.dispose();
    super.dispose();
  }

  List<String> _mimeTypesForTool(String id) {
    return switch (id) {
      'images-to-pdf' || 'scan-to-pdf' => const [
          'image/jpeg',
          'image/png',
          'image/webp',
          'image/tiff',
        ],
      'ocr' => const [
          'application/pdf',
          'image/jpeg',
          'image/png',
          'image/webp',
          'image/tiff',
        ],
      'tiff-to-pdf' => const ['image/tiff', 'image/*'],
      'html-to-pdf' => const ['text/html'],
      _ => const ['application/pdf'],
    };
  }

  String _pickLabelForTool(ToolEntry tool) {
    return switch (tool.id) {
      'images-to-pdf' || 'scan-to-pdf' => 'Add Images',
      'ocr' => 'Choose PDF or image',
      'tiff-to-pdf' => 'Add TIFFs',
      'html-to-pdf' => 'Choose HTML',
      _ => tool.isMultiFile ? 'Add PDFs' : 'Choose PDF',
    };
  }

  ToolEntry? _findTool(AppState state) {
    for (final t in state.tools) {
      if (t.id == widget.toolId) return t;
    }
    return null;
  }

  List<PickedDocument> _effectiveInputs(AppState state, ToolEntry tool) {
    final docs = tool.isMultiFile
        ? state.workspaceDocs
        : (state.selectedDoc != null ? [state.selectedDoc!] : <PickedDocument>[]);

    if (widget.toolId == 'unlock' && _unlockPwController.text.isNotEmpty) {
      return docs
          .map((d) => d.copyWith(password: _unlockPwController.text))
          .toList(growable: false);
    }
    return docs;
  }

  Map<String, dynamic> _buildOptionsMap() {
    final map = <String, dynamic>{..._options};
    if (widget.toolId == 'rotate' ||
        widget.toolId == 'extract-pages' ||
        widget.toolId == 'remove-pages') {
      map['pages'] = _pagesController.text.trim().isEmpty
          ? 'all'
          : _pagesController.text.trim();
    } else if (widget.toolId == 'split-ranges') {
      map['ranges'] = _pagesController.text.trim().isEmpty
          ? 'all'
          : _pagesController.text.trim();
    } else if (widget.toolId == 'protect') {
      final userPw = _userPwController.text;
      final ownerPw = _ownerPwController.text;
      map['user_password'] = userPw.isEmpty ? null : userPw;
      map['owner_password'] = ownerPw.isEmpty ? null : ownerPw;
    }
    return map;
  }

  Future<void> _refreshPreview() async {
    final state = ref.read(appControllerProvider);
    final tool = _findTool(state);
    if (tool == null) return;
    final primaryDoc = tool.isMultiFile
        ? (state.workspaceDocs.isEmpty ? null : state.workspaceDocs.first)
        : state.selectedDoc;
    final stem = primaryDoc == null
        ? 'document'
        : primaryDoc.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
    try {
      final name = await ref.read(platformProvider).previewOutputName(
            patternText: state.namingPattern,
            sourceStem: stem,
            toolLabel: tool.label,
          );
      if (mounted) {
        setState(() => _previewName = name);
      }
    } catch (_) {
      // Ignore preview issues if pattern was invalid.
    }
  }

  Future<void> _run(ToolEntry tool) async {
    final state = ref.read(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final platform = ref.read(platformProvider);
    final inputs = _effectiveInputs(state, tool);
    if (inputs.isEmpty) {
      setState(() => _validationError = 'Select at least one input document first.');
      return;
    }
    final opts = _buildOptionsMap();

    setState(() {
      _running = true;
      _validationError = null;
    });

    try {
      if (tool.id == 'html-to-pdf') {
        final lower = inputs.first.name.toLowerCase();
        if (!lower.endsWith('.html') && !lower.endsWith('.htm')) {
          if (!mounted) return;
          setState(() {
            _running = false;
            _validationError = 'Select an .html or .htm file for HTML to PDF.';
          });
          return;
        }
      } else {
        final validation = await platform.validateToolRequest(
          toolId: tool.id,
          options: opts,
          inputs: inputs,
        );
        if (!validation.valid) {
          if (!mounted) return;
          setState(() {
            _running = false;
            _validationError =
                validation.errorMessage ?? 'Invalid tool options or inputs.';
          });
          return;
        }
      }

      final job = await controller.executeTool(
        tool: tool,
        options: opts,
        inputs: inputs,
      );
      if (!mounted) return;
      setState(() {
        _running = false;
        _latestJob = job;
        if (job.status == JobRunStatus.failed) {
          _validationError = '${job.errorCode ?? 'ERROR'}: ${job.errorMessage ?? 'Execution failed'}';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _validationError = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final c = context.inkColors;
    final theme = Theme.of(context);
    final tool = _findTool(state);

    if (tool == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.toolId)),
        body: const Center(child: Text('Tool not found in registry.')),
      );
    }

    final inputs = _effectiveInputs(state, tool);

    return PopScope(
      canPop: !_running,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _running && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Processing in isolated worker... please wait until completion.',
              ),
            ),
          );
        }
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(tool.displayName),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 840;
          final inputAndOptions = <Widget>[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            tool.isMultiFile
                                ? 'Input Queue (${inputs.length} files)'
                                : 'Selected Input',
                            style: theme.textTheme.titleSmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (tool.id == 'scan-to-pdf' || tool.id == 'images-to-pdf')
                              IconButton(
                                tooltip: 'Capture Photo',
                                onPressed: () async {
                                  final messenger = ScaffoldMessenger.of(context);
                                  try {
                                    final scan = await controller.capturePhotoAndAdd();
                                    if (scan != null) await _refreshPreview();
                                  } catch (e) {
                                    messenger.showSnackBar(
                                      SnackBar(content: Text(e.toString())),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.photo_camera_outlined, size: 20),
                              ),
                            TextButton.icon(
                              onPressed: () async {
                                await controller.pickAndAddDocuments(
                                  allowMultiple: tool.isMultiFile,
                                  mimeTypes: _mimeTypesForTool(tool.id),
                                );
                                await _refreshPreview();
                              },
                              icon: const Icon(Icons.add, size: 18),
                              label: Text(_pickLabelForTool(tool)),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (inputs.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          tool.isMultiFile
                              ? 'Add two or more PDFs to combine them in order.'
                              : tool.id == 'ocr'
                                  ? 'Choose a PDF or image to recognize text.'
                                  : 'Choose a PDF to process safely in the isolated worker.',
                          style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
                        ),
                      )
                    else
                      for (var i = 0; i < inputs.length; i++)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            radius: 13,
                            backgroundColor: c.accentSurface,
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontSize: 12,
                                color: c.accent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          title: Text(
                            inputs[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            [
                              formatBytesCompact(inputs[i].sizeBytes),
                              if (inputs[i].report != null)
                                '${inputs[i].report!.pageCount} pages',
                            ].join(' | '),
                            style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
                          ),
                          trailing: tool.isMultiFile && inputs.length > 1
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.arrow_upward, size: 18),
                                      onPressed: i > 0
                                          ? () => controller.moveWorkspaceDoc(i, i - 1)
                                          : null,
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.arrow_downward, size: 18),
                                      onPressed: i < inputs.length - 1
                                          ? () => controller.moveWorkspaceDoc(i, i + 1)
                                          : null,
                                    ),
                                  ],
                                )
                              : null,
                        ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Options', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 12),
                    ..._buildOptionWidgets(tool),
                  ],
                ),
              ),
            ),
          ];

          final executionAndResults = <Widget>[
            if (_previewName != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(InkPaperTheme.controlRadius),
                  border: Border.all(color: c.border, width: 1),
                ),
                child: Row(
                  children: [
                    Icon(Icons.label_outline, size: 18, color: c.textMuted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Output name preview: $_previewName',
                        style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_validationError != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.accentSurface,
                  borderRadius: BorderRadius.circular(InkPaperTheme.controlRadius),
                  border: Border.all(color: c.danger, width: 1),
                ),
                child: Text(
                  _validationError!,
                  style: TextStyle(color: c.danger, fontWeight: FontWeight.w500),
                ),
              ),
              const SizedBox(height: 12),
            ],
            FilledButton.icon(
              onPressed: (_running || !tool.isAvailable) ? null : () => _run(tool),
              icon: _running
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: c.onAccent,
                      ),
                    )
                  : const Icon(Icons.play_arrow_outlined),
              label: Text(_running ? 'Processing in Isolated Worker...' : 'Run ${tool.displayName}'),
            ),
            if (_latestJob != null) ...[
              Builder(
                builder: (ctx) {
                  var liveJob = _latestJob!;
                  for (final j in state.jobs) {
                    if (j.id == _latestJob!.id) {
                      liveJob = j;
                      break;
                    }
                  }
                  if (liveJob.outputs.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 20),
                    child: StagedOutputsSection(
                      job: liveJob,
                      onChainOutput: (out) async {
                        await controller.addStagedOutputToWorkspace(out);
                        if (context.mounted) {
                          context.push(
                            '/viewer?path=${Uri.encodeComponent(out.path)}',
                          );
                        }
                      },
                    ),
                  );
                },
              ),
            ],
          ];

          if (!wide) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ...inputAndOptions,
                const SizedBox(height: 12),
                ...executionAndResults,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: inputAndOptions,
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: c.border),
              Expanded(
                flex: 2,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: executionAndResults,
                ),
              ),
            ],
          );
        },
      ),
    ),
    );
  }

  List<Widget> _buildOptionWidgets(ToolEntry tool) {
    final id = tool.id;
    if (id == 'rotate') {
      final currentAngle = (_options['angle'] as String?) ?? '90';
      return [
        TextField(
          controller: _pagesController,
          decoration: const InputDecoration(
            labelText: 'Pages (e.g. all, 1, 2-4, last)',
          ),
        ),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: '90', label: Text('90 deg')),
            ButtonSegment(value: '180', label: Text('180 deg')),
            ButtonSegment(value: '270', label: Text('270 deg')),
          ],
          selected: {currentAngle},
          onSelectionChanged: (sel) => setState(() => _options['angle'] = sel.first),
        ),
      ];
    }

    if (id == 'compress') {
      return [
        CompressPresetPicker(
          value: (_options['preset'] as String?) ?? 'recommended',
          onChanged: (v) => setState(() => _options['preset'] = v),
        ),
        const SizedBox(height: 8),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Advanced options'),
          children: _schemaDrivenFields(
            tool.optionsSchema,
            skipKeys: const {'tool', 'preset'},
          ),
        ),
      ];
    }

    if (id == 'extract-pages') {
      final oneFile = _options['one_file'] as bool? ?? true;
      return [
        TextField(
          controller: _pagesController,
          decoration: const InputDecoration(
            labelText: 'Pages to Extract (e.g. 1,3-5,last)',
          ),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Combine extracted pages into one PDF'),
          value: oneFile,
          onChanged: (v) => setState(() => _options['one_file'] = v),
        ),
      ];
    }

    if (id == 'remove-pages') {
      return [
        TextField(
          controller: _pagesController,
          decoration: const InputDecoration(
            labelText: 'Pages to Remove (e.g. 1, 3-4)',
          ),
        ),
      ];
    }

    if (id == 'split-ranges') {
      final mergeOne = _options['merge_into_one'] as bool? ?? false;
      return [
        TextField(
          controller: _pagesController,
          decoration: const InputDecoration(
            labelText: 'Split Ranges (e.g. 1-2,3-5,6-)',
          ),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Merge selected ranges into one file'),
          value: mergeOne,
          onChanged: (v) => setState(() => _options['merge_into_one'] = v),
        ),
      ];
    }

    if (id == 'protect') {
      return [
        TextField(
          controller: _userPwController,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Open Password (required to view PDF)',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _ownerPwController,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Owner Password (optional permissions lock)',
          ),
        ),
        const SizedBox(height: 8),
        ..._schemaDrivenFields(
          tool.optionsSchema,
          skipKeys: const {'tool', 'user_password', 'owner_password'},
        ),
      ];
    }

    if (id == 'unlock') {
      return [
        TextField(
          controller: _unlockPwController,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Current PDF Password',
          ),
        ),
      ];
    }

    if (id == 'annotate' || id == 'sign-pdf' || id == 'redact' || id == 'edit-pdf') {
      final selected = ref.read(appControllerProvider).selectedDoc;
      final canvasMode = id == 'redact' ? 'redact' : 'annotate';
      return [
        if (selected != null && selected.isPdf)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: FilledButton.tonalIcon(
              onPressed: () => context.push(
                '/canvas?mode=$canvasMode&path=${Uri.encodeComponent(selected.path)}',
              ),
              icon: Icon(
                id == 'redact' ? Icons.draw_outlined : Icons.gesture,
              ),
              label: Text(
                id == 'redact'
                    ? 'Open Redaction Touch Canvas'
                    : 'Open Touch Canvas on Page Preview',
              ),
            ),
          ),
        ..._schemaDrivenFields(
          tool.optionsSchema,
          skipKeys: const {'tool', 'annotations', 'items', 'areas', 'ai'},
        ),
      ];
    }

    if (id == 'digital-sign') {
      final certPath = _options['pfx_path'] as String?;
      final certName = certPath?.split(RegExp(r'[/\\]')).last;
      return [
        OutlinedButton.icon(
          onPressed: () async {
            final picked = await ref.read(platformProvider).pickDocuments(
              allowMultiple: false,
              mimeTypes: const ['application/x-pkcs12', '*/*'],
            );
            if (picked.isNotEmpty && mounted) {
              setState(() {
                _options['source'] = 'pfx';
                _options['pfx_path'] = picked.first.path;
              });
            }
          },
          icon: const Icon(Icons.verified_outlined, size: 18),
          label: Text(
            certName == null ? 'Choose .pfx / .p12 Certificate' : 'Cert: $certName',
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: (_options['pfx_password'] ?? '').toString(),
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Certificate Password'),
          onChanged: (v) {
            if (v.isEmpty) {
              _options.remove('pfx_password');
            } else {
              _options['pfx_password'] = v;
            }
          },
        ),
        const SizedBox(height: 12),
        ..._schemaDrivenFields(
          tool.optionsSchema,
          skipKeys: const {
            'tool',
            'source',
            'pfx_path',
            'pfx_password',
            'thumbprint',
            'timestamp_url',
            'allow_network',
          },
        ),
      ];
    }

    final schemaWidgets = _schemaDrivenFields(
      tool.optionsSchema,
      skipKeys: const {'tool'},
    );
    if (schemaWidgets.isEmpty) {
      return [
        const Text('This operation runs directly with safe Quirewise defaults.'),
      ];
    }
    return schemaWidgets;
  }

  Map<String, dynamic>? _asStringMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    return null;
  }

  List<Widget> _schemaDrivenFields(
    Map<String, dynamic> schema, {
    Set<String> skipKeys = const {},
  }) {
    final props = _asStringMap(schema['properties']);
    if (props == null || props.isEmpty) return const [];
    final defs = _asStringMap(schema[r'$defs']) ??
        _asStringMap(schema['definitions']) ??
        const <String, dynamic>{};

    final widgets = <Widget>[];
    for (final entry in props.entries) {
      final key = entry.key;
      if (skipKeys.contains(key)) continue;
      final prop = _asStringMap(entry.value);
      if (prop == null) continue;

      final resolved = _resolveSchemaRef(prop, defs);
      final title = _humanKey(key);
      final type = resolved['type'];
      final enumValues = _extractEnumValues(resolved, defs);

      if (enumValues != null && enumValues.isNotEmpty) {
        final current = _options[key]?.toString() ??
            resolved['default']?.toString() ??
            enumValues.first;
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DropdownButtonFormField<String>(
              initialValue: enumValues.contains(current) ? current : enumValues.first,
              decoration: InputDecoration(labelText: title),
              items: enumValues
                  .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _options[key] = v);
              },
            ),
          ),
        );
      } else if (type == 'boolean') {
        final current =
            (_options[key] as bool?) ?? (resolved['default'] as bool? ?? false);
        widgets.add(
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(title),
            value: current,
            onChanged: (v) => setState(() => _options[key] = v),
          ),
        );
      } else if (type == 'integer' || type == 'number') {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextFormField(
              initialValue: (_options[key] ?? resolved['default'] ?? '').toString(),
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: title),
              onChanged: (v) {
                final trimmed = v.trim();
                if (trimmed.isEmpty) {
                  _options.remove(key);
                } else if (type == 'integer') {
                  final parsed = int.tryParse(trimmed);
                  if (parsed != null) _options[key] = parsed;
                } else {
                  final parsed = double.tryParse(trimmed);
                  if (parsed != null) _options[key] = parsed;
                }
              },
            ),
          ),
        );
      } else if (type == 'string') {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextFormField(
              initialValue: (_options[key] ?? resolved['default'] ?? '').toString(),
              decoration: InputDecoration(labelText: title),
              onChanged: (v) {
                if (v.isEmpty) {
                  _options.remove(key);
                } else {
                  _options[key] = v;
                }
              },
            ),
          ),
        );
      } else if (type == 'array') {
        final items = _asStringMap(resolved['items']);
        if (items != null && items['type'] == 'string') {
          final currentList = _options[key] is List
              ? (_options[key] as List).map((e) => e.toString()).join(', ')
              : '';
          widgets.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextFormField(
                initialValue: currentList,
                decoration: InputDecoration(
                  labelText: '$title (comma separated)',
                ),
                onChanged: (v) {
                  final list = v
                      .split(',')
                      .map((e) => e.trim())
                      .where((e) => e.isNotEmpty)
                      .toList();
                  if (list.isEmpty) {
                    _options.remove(key);
                  } else {
                    _options[key] = list;
                  }
                },
              ),
            ),
          );
        }
      } else if (type == 'object') {
        final subProps = _asStringMap(resolved['properties']);
        if (subProps != null && subProps.isNotEmpty) {
          final currentObj = _asStringMap(_options[key]) ?? <String, dynamic>{};
          widgets.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.inkColors.surface2,
                  borderRadius: BorderRadius.circular(InkPaperTheme.controlRadius),
                  border: Border.all(color: context.inkColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(height: 8),
                    for (final subEntry in subProps.entries)
                      if (_asStringMap(subEntry.value) case final subProp?)
                        if (subProp['type'] == 'number' ||
                            subProp['type'] == 'integer' ||
                            subProp['type'] == 'string')
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: TextFormField(
                              initialValue: (currentObj[subEntry.key] ??
                                      subProp['default'] ??
                                      '')
                                  .toString(),
                              keyboardType: (subProp['type'] == 'number' ||
                                      subProp['type'] == 'integer')
                                  ? TextInputType.number
                                  : TextInputType.text,
                              decoration: InputDecoration(
                                labelText: _humanKey(subEntry.key),
                                isDense: true,
                              ),
                              onChanged: (v) {
                                final nextMap = Map<String, dynamic>.from(
                                    _asStringMap(_options[key]) ?? const {});
                                final trimmed = v.trim();
                                if (trimmed.isEmpty) {
                                  nextMap.remove(subEntry.key);
                                } else if (subProp['type'] == 'integer') {
                                  final parsed = int.tryParse(trimmed);
                                  if (parsed != null) nextMap[subEntry.key] = parsed;
                                } else if (subProp['type'] == 'number') {
                                  final parsed = double.tryParse(trimmed);
                                  if (parsed != null) nextMap[subEntry.key] = parsed;
                                } else {
                                  nextMap[subEntry.key] = v;
                                }
                                if (nextMap.isEmpty) {
                                  _options.remove(key);
                                } else {
                                  _options[key] = nextMap;
                                }
                              },
                            ),
                          ),
                  ],
                ),
              ),
            ),
          );
        }
      }
    }
    return widgets;
  }

  Map<String, dynamic> _resolveSchemaRef(
    Map<String, dynamic> prop,
    Map<String, dynamic> defs,
  ) {
    final refPath = prop[r'$ref'] as String?;
    if (refPath != null && refPath.contains('/')) {
      final key = refPath.split('/').last;
      final target = _asStringMap(defs[key]);
      if (target != null) {
        return {...target, ...prop};
      }
    }
    final anyOf = prop['anyOf'] as List<dynamic>?;
    if (anyOf != null) {
      for (final candidate in anyOf) {
        final candMap = _asStringMap(candidate);
        if (candMap != null && candMap['type'] != 'null') {
          return _resolveSchemaRef(candMap, defs);
        }
      }
    }
    return prop;
  }

  List<String>? _extractEnumValues(
    Map<String, dynamic> prop,
    Map<String, dynamic> defs,
  ) {
    final direct = prop['enum'] as List<dynamic>?;
    if (direct != null) {
      return direct.map((e) => e.toString()).toList();
    }
    final oneOf = prop['oneOf'] as List<dynamic>?;
    if (oneOf != null) {
      final values = <String>[];
      for (final item in oneOf) {
        final itemMap = _asStringMap(item);
        if (itemMap != null && itemMap['const'] != null) {
          values.add(itemMap['const'].toString());
        } else if (itemMap != null && itemMap['enum'] is List) {
          for (final v in itemMap['enum'] as List) {
            values.add(v.toString());
          }
        }
      }
      if (values.isNotEmpty) return values;
    }
    final resolved = _resolveSchemaRef(prop, defs);
    final nested = resolved['enum'] as List<dynamic>?;
    if (nested != null) return nested.map((e) => e.toString()).toList();
    return null;
  }

  String _humanKey(String raw) {
    return raw
        .split('_')
        .where((s) => s.isNotEmpty)
        .map((s) => '${s[0].toUpperCase()}${s.substring(1)}')
        .join(' ');
  }
}

class StagedOutputsSection extends ConsumerWidget {
  const StagedOutputsSection({
    super.key,
    required this.job,
    this.onChainOutput,
  });

  final ExecutionJob job;
  final ValueChanged<StagedOutput>? onChainOutput;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(appControllerProvider.notifier);
    final platform = ref.read(platformProvider);
    final directDownloads = ref.watch(appControllerProvider.select((state) => state.directDownloads));
    final c = context.inkColors;
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.check_circle_outline, color: c.success, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Staged Outputs (${job.outputs.length})',
                    style: theme.textTheme.titleSmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final out in job.outputs) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.surface2,
                  borderRadius: BorderRadius.circular(InkPaperTheme.controlRadius),
                  border: Border.all(color: c.border, width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      out.name,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        formatBytesCompact(out.bytes),
                        if (out.pages != null) '${out.pages} pages',
                        if (out.savedDestination != null)
                          'Saved to ${out.savedDestination}',
                      ].join(' | '),
                      style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (directDownloads)
                          FilledButton.icon(
                            onPressed: () async {
                              final dest = await controller.saveOutputToDownloads(job.id, out);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Saved to $dest')),
                                );
                              }
                            },
                            icon: const Icon(Icons.download_outlined, size: 18),
                            label: Text(
                              out.savedDestination == null ? 'Save to Downloads' : 'Saved',
                            ),
                          ),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final uri = await controller.saveOutputWithPicker(job.id, out);
                            if (uri != null && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Saved to chosen location')),
                              );
                            }
                          },
                          icon: const Icon(Icons.save_as_outlined, size: 18),
                          label: const Text('Save As'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => platform.shareFile(
                            sourcePath: out.path,
                            mimeType: out.mimeType,
                          ),
                          icon: const Icon(Icons.share_outlined, size: 18),
                          label: const Text('Share'),
                        ),
                        if (out.isPdf)
                          OutlinedButton.icon(
                            onPressed: () async {
                              if (onChainOutput != null) {
                                onChainOutput!(out);
                              } else {
                                await controller.addStagedOutputToWorkspace(out);
                                if (context.mounted) {
                                  context.push(
                                    '/viewer?path=${Uri.encodeComponent(out.path)}',
                                  );
                                }
                              }
                            },
                            icon: const Icon(Icons.visibility_outlined, size: 18),
                            label: const Text('Open in Viewer'),
                          )
                        else
                          OutlinedButton.icon(
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              try {
                                await platform.openExternal(
                                  sourcePath: out.path,
                                  mimeType: out.mimeType,
                                );
                              } catch (e) {
                                messenger.showSnackBar(
                                  SnackBar(content: Text(e.toString())),
                                );
                              }
                            },
                            icon: const Icon(Icons.open_in_new_outlined, size: 18),
                            label: const Text('Open File'),
                          ),
                      ],
                    ),
                    if (out.isPdf) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Continue with:',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: c.textMuted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          for (final next in const [
                            ('compress', 'Compress'),
                            ('protect', 'Protect'),
                            ('watermark', 'Watermark'),
                          ])
                            ActionChip(
                              label: Text(next.$2),
                              onPressed: () async {
                                await controller.addStagedOutputToWorkspace(out);
                                if (context.mounted) {
                                  context.push('/tool/${next.$1}');
                                }
                              },
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
