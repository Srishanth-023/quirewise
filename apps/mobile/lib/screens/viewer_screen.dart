import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../models/mobile_models.dart';
import '../platform/android_bridge.dart';
import '../state/app_providers.dart';
import '../theme/ink_paper_theme.dart';

class ViewerScreen extends ConsumerStatefulWidget {
  const ViewerScreen({super.key, required this.filePath});

  final String filePath;

  @override
  ConsumerState<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends ConsumerState<ViewerScreen> {
  InspectReport? _report;
  String? _password;
  bool _loading = true;
  String? _error;
  int _currentPage = 0;
  final Map<int, RenderedPageThumb> _pageCache = {};
  final Set<int> _loadingPages = {};

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadDocument);
  }

  Future<void> _loadDocument() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final controller = ref.read(appControllerProvider.notifier);
    try {
      final report = await controller.inspectDocument(
        widget.filePath,
        password: _password,
      );
      if (!mounted) return;
      if (report.locked) {
        setState(() {
          _report = report;
          _loading = false;
        });
        await _promptPassword();
        return;
      }
      setState(() {
        _report = report;
        _loading = false;
      });
      await _ensurePageRendered(0);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString();
        _loading = false;
      });
    }
  }

  Future<void> _promptPassword() async {
    final entered = await showDialog<String>(
      context: context,
      builder: (_) => const _ViewerPromptDialog(
        title: 'Unlock PDF',
        description: 'This document requires a password to view or process.',
        labelText: 'Password',
        confirmLabel: 'Open',
        obscureText: true,
      ),
    );
    if (entered != null && entered.isNotEmpty) {
      _password = entered;
      _pageCache.clear();
      await _loadDocument();
    }
  }

  Future<void> _ensurePageRendered(int pageIndex) async {
    if (_report == null || _report!.locked) return;
    if (pageIndex < 0 || pageIndex >= _report!.pageCount) return;
    if (_pageCache.containsKey(pageIndex) || _loadingPages.contains(pageIndex)) {
      return;
    }
    _loadingPages.add(pageIndex);
    try {
      final platform = ref.read(platformProvider);
      final thumb = await platform.renderPageThumb(
        filePath: widget.filePath,
        pageZeroBased: pageIndex,
        maxEdge: 1440,
        password: _password,
      );
      if (!mounted) return;
      setState(() {
        _pageCache[pageIndex] = thumb;
      });
    } on WorkerFailureException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } finally {
      _loadingPages.remove(pageIndex);
    }
  }

  void _goToPage(int pageIndex) {
    final count = _report?.pageCount ?? 0;
    if (count == 0) return;
    final clamped = pageIndex.clamp(0, count - 1);
    setState(() => _currentPage = clamped);
    _ensurePageRendered(clamped);
    if (clamped + 1 < count) {
      _ensurePageRendered(clamped + 1);
    }
  }

  Future<void> _showJumpToPageDialog() async {
    final count = _report?.pageCount ?? 0;
    if (count <= 1) return;
    final raw = await showDialog<String>(
      context: context,
      builder: (_) => _ViewerPromptDialog(
        title: 'Jump to Page',
        labelText: 'Page number (1-$count)',
        confirmLabel: 'Go',
        initialValue: '${_currentPage + 1}',
        keyboardType: TextInputType.number,
      ),
    );
    final chosen = raw == null ? null : int.tryParse(raw.trim());
    if (chosen != null) {
      _goToPage(chosen - 1);
    }
  }

  void _showPageGridSheet() {
    final count = _report?.pageCount ?? 0;
    if (count == 0) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) {
        final platform = ref.read(platformProvider);
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          builder: (ctx, scrollCtrl) {
            final c = ctx.inkColors;
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('All Pages ($count)',
                          style: Theme.of(ctx).textTheme.titleMedium),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(sheetCtx).pop();
                          _showJumpToPageDialog();
                        },
                        icon: const Icon(Icons.tag, size: 16),
                        label: const Text('Go to #'),
                      ),
                    ],
                  ),
                ),
                Divider(color: c.border, height: 1),
                Expanded(
                  child: GridView.builder(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.all(14),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 170,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.74,
                    ),
                    itemCount: count,
                    itemBuilder: (ctx, idx) {
                      final active = idx == _currentPage;
                      return InkWell(
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          _goToPage(idx);
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            color: c.surface,
                            borderRadius: BorderRadius.circular(InkPaperTheme.cardRadius),
                            border: Border.all(
                              color: active ? c.accent : c.border,
                              width: active ? 2 : 1,
                            ),
                          ),
                          child: Column(
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: _GridThumbTile(
                                    filePath: widget.filePath,
                                    pageIndex: idx,
                                    password: _password,
                                    cached: _pageCache[idx],
                                    platform: platform,
                                  ),
                                ),
                              ),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(vertical: 5),
                                decoration: BoxDecoration(
                                  color: active ? c.accentSurface : c.surface2,
                                  border: Border(top: BorderSide(color: c.border)),
                                ),
                                child: Text(
                                  'Page ${idx + 1}',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                                        color: active ? c.accent : c.text,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showInspectSheet() {
    final report = _report;
    if (report == null) return;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final c = ctx.inkColors;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: ListView(
            shrinkWrap: true,
            children: [
              Text('Document Inspection', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 12),
              _FactRow(label: 'Pages', value: '${report.pageCount}'),
              _FactRow(label: 'Size', value: formatBytesCompact(report.fileSize)),
              _FactRow(label: 'PDF Version', value: report.pdfVersion ?? 'Unknown'),
              _FactRow(
                label: 'Encryption',
                value: report.encryptionMethod ?? (report.locked ? 'Locked' : 'None'),
              ),
              _FactRow(label: 'Searchable Text', value: report.hasTextLayer ? 'Yes' : 'No (Scanned)'),
              _FactRow(label: 'Forms', value: report.hasForms ? 'Present' : 'None'),
              _FactRow(label: 'JavaScript', value: report.hasJavascript ? 'Detected' : 'None'),
              _FactRow(label: 'Embedded Files', value: '${report.embeddedFiles}'),
              _FactRow(label: 'Digital Signatures', value: '${report.signatureCount}'),
              if (report.pages.isNotEmpty)
                _FactRow(
                  label: 'Page 1 Dimensions',
                  value:
                      '${report.pages.first.widthPt.round()} x ${report.pages.first.heightPt.round()} pt (${report.pages.first.rotation} deg)',
                ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      context.push('/tool/rotate');
                    },
                    icon: const Icon(Icons.rotate_right, size: 18),
                    label: const Text('Rotate'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      context.push('/tool/compress');
                    },
                    icon: const Icon(Icons.compress, size: 18),
                    label: const Text('Compress'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      context.push('/tool/split-ranges');
                    },
                    icon: const Icon(Icons.call_split, size: 18),
                    label: const Text('Split'),
                  ),
                ],
              ),
              Divider(color: c.border, height: 24),
              Text(
                'Rendered via PDFium inside Android isolatedProcess',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: c.textMuted),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.inkColors;
    final theme = Theme.of(context);
    final fileName = widget.filePath.split(RegExp(r'[/\\]')).last;
    final pageCount = _report?.pageCount ?? 0;
    final currentThumb = _pageCache[_currentPage];

    return Scaffold(
      appBar: AppBar(
        title: Text(fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if ((_report?.pageCount ?? 0) > 1 && !(_report?.locked ?? false))
            IconButton(
              tooltip: 'Page Grid',
              icon: const Icon(Icons.grid_view_outlined),
              onPressed: _showPageGridSheet,
            ),
          if (_report != null)
            IconButton(
              tooltip: 'Inspect Facts',
              icon: const Icon(Icons.info_outline),
              onPressed: _showInspectSheet,
            ),
          PopupMenuButton<String>(
            tooltip: 'Document Tools',
            onSelected: (toolId) {
              ref.read(appControllerProvider.notifier).selectDocument(widget.filePath);
              if (toolId == 'canvas-annotate') {
                context.push(
                  '/canvas?mode=annotate&path=${Uri.encodeComponent(widget.filePath)}',
                );
              } else if (toolId == 'canvas-redact') {
                context.push(
                  '/canvas?mode=redact&path=${Uri.encodeComponent(widget.filePath)}',
                );
              } else if (toolId == 'recipes') {
                context.push('/recipes');
              } else {
                context.push('/tool/$toolId');
              }
            },
            itemBuilder: (ctx) => const [
              PopupMenuItem(value: 'canvas-annotate', child: Text('Draw & Annotate Canvas')),
              PopupMenuItem(value: 'canvas-redact', child: Text('Redaction Canvas')),
              PopupMenuItem(value: 'rotate', child: Text('Rotate Pages')),
              PopupMenuItem(value: 'compress', child: Text('Compress PDF')),
              PopupMenuItem(value: 'split-ranges', child: Text('Split by Ranges')),
              PopupMenuItem(value: 'extract-pages', child: Text('Extract Pages')),
              PopupMenuItem(value: 'remove-pages', child: Text('Remove Pages')),
              PopupMenuItem(value: 'watermark', child: Text('Add Watermark')),
              PopupMenuItem(value: 'page-numbers', child: Text('Add Page Numbers')),
              PopupMenuItem(value: 'protect', child: Text('Protect with Password')),
              PopupMenuItem(value: 'digital-sign', child: Text('Digital Signature (.pfx)')),
              PopupMenuItem(value: 'edit-metadata', child: Text('Edit Metadata')),
              PopupMenuItem(value: 'pdf-to-text', child: Text('Export to Text')),
              PopupMenuItem(value: 'recipes', child: Text('Run Automation Recipe')),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : (_report?.locked ?? false)
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_outline, size: 42, color: c.accent),
                      const SizedBox(height: 12),
                      const Text('This PDF is password protected.'),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _promptPassword,
                        child: const Text('Enter Password'),
                      ),
                    ],
                  ),
                )
              : _error != null && currentThumb == null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.error_outline, color: c.danger, size: 36),
                            const SizedBox(height: 10),
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: _loadDocument,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final showSupportingPane =
                            constraints.maxWidth >= 720 && _report != null;
                        final canvasPane = Column(
                          children: [
                            Expanded(
                              child: Container(
                                color: c.surface2,
                                width: double.infinity,
                                child: currentThumb == null
                                    ? const Center(
                                        child: CircularProgressIndicator(),
                                      )
                                    : InteractiveViewer(
                                        minScale: 0.75,
                                        maxScale: 4.5,
                                        child: Center(
                                          child: Container(
                                            margin: const EdgeInsets.all(14),
                                            decoration: BoxDecoration(
                                              color: c.paper,
                                              border: Border.all(
                                                color: c.border,
                                                width: 1,
                                              ),
                                            ),
                                            child: Image.memory(
                                              currentThumb.pngBytes,
                                              fit: BoxFit.contain,
                                              gaplessPlayback: true,
                                            ),
                                          ),
                                        ),
                                      ),
                              ),
                            ),
                            if (pageCount > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: c.surface,
                                  border: Border(
                                    top: BorderSide(color: c.border, width: 1),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    IconButton(
                                      constraints: const BoxConstraints(
                                        minWidth:
                                            InkPaperSpacing.minTouchTarget,
                                        minHeight:
                                            InkPaperSpacing.minTouchTarget,
                                      ),
                                      onPressed: _currentPage > 0
                                          ? () => _goToPage(_currentPage - 1)
                                          : null,
                                      icon: const Icon(Icons.chevron_left),
                                    ),
                                    Expanded(
                                      child: pageCount > 1
                                          ? Slider(
                                              value: _currentPage.toDouble(),
                                              min: 0,
                                              max: (pageCount - 1).toDouble(),
                                              divisions: pageCount - 1,
                                              label: 'Page ${_currentPage + 1}',
                                              onChanged: (v) =>
                                                  _goToPage(v.round()),
                                            )
                                          : Center(
                                              child: Text(
                                                'Page 1 of 1',
                                                style:
                                                    theme.textTheme.bodySmall,
                                              ),
                                            ),
                                    ),
                                    IconButton(
                                      constraints: const BoxConstraints(
                                        minWidth:
                                            InkPaperSpacing.minTouchTarget,
                                        minHeight:
                                            InkPaperSpacing.minTouchTarget,
                                      ),
                                      onPressed: _currentPage < pageCount - 1
                                          ? () => _goToPage(_currentPage + 1)
                                          : null,
                                      icon: const Icon(Icons.chevron_right),
                                    ),
                                    const SizedBox(width: 4),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(4),
                                      onTap: _showPageGridSheet,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 6,
                                        ),
                                        child: Text(
                                          '${_currentPage + 1} / $pageCount',
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                            color: c.accent,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        );

                        if (!showSupportingPane) return canvasPane;

                        final report = _report!;
                        return Row(
                          children: [
                            Expanded(flex: 3, child: canvasPane),
                            VerticalDivider(
                              width: 1,
                              thickness: 1,
                              color: c.border,
                            ),
                            SizedBox(
                              width: 300,
                              child: ListView(
                                padding: const EdgeInsets.all(16),
                                children: [
                                  Text(
                                    'Document Facts',
                                    style: theme.textTheme.titleSmall,
                                  ),
                                  const SizedBox(height: 10),
                                  _FactRow(
                                    label: 'Pages',
                                    value: '${report.pageCount}',
                                  ),
                                  _FactRow(
                                    label: 'Size',
                                    value: formatBytesCompact(report.fileSize),
                                  ),
                                  _FactRow(
                                    label: 'Encryption',
                                    value: report.encryptionMethod ?? 'None',
                                  ),
                                  _FactRow(
                                    label: 'Text Layer',
                                    value: report.hasTextLayer ? 'Yes' : 'No',
                                  ),
                                  const SizedBox(height: 14),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: () {
                                          ref
                                              .read(
                                                appControllerProvider.notifier,
                                              )
                                              .selectDocument(widget.filePath);
                                          context.push('/tool/rotate');
                                        },
                                        icon: const Icon(
                                          Icons.rotate_right,
                                          size: 16,
                                        ),
                                        label: const Text('Rotate'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () {
                                          ref
                                              .read(
                                                appControllerProvider.notifier,
                                              )
                                              .selectDocument(widget.filePath);
                                          context.push('/tool/compress');
                                        },
                                        icon: const Icon(
                                          Icons.compress,
                                          size: 16,
                                        ),
                                        label: const Text('Compress'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
    );
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.inkColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: c.textMuted)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _GridThumbTile extends StatefulWidget {
  const _GridThumbTile({
    required this.filePath,
    required this.pageIndex,
    required this.platform,
    this.password,
    this.cached,
  });

  final String filePath;
  final int pageIndex;
  final String? password;
  final RenderedPageThumb? cached;
  final QuirewisePlatform platform;

  @override
  State<_GridThumbTile> createState() => _GridThumbTileState();
}

class _GridThumbTileState extends State<_GridThumbTile> {
  RenderedPageThumb? _thumb;

  @override
  void initState() {
    super.initState();
    _thumb = widget.cached;
    if (_thumb == null) {
      Future.microtask(() async {
        try {
          final rendered = await widget.platform.renderPageThumb(
            filePath: widget.filePath,
            pageZeroBased: widget.pageIndex,
            maxEdge: 320,
            password: widget.password,
          );
          if (mounted) setState(() => _thumb = rendered);
        } catch (_) {
          // Leave placeholder icon cleanly if cancelled/failed.
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_thumb == null) {
      return const Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return Image.memory(
      _thumb!.pngBytes,
      fit: BoxFit.contain,
      gaplessPlayback: true,
    );
  }
}

class _ViewerPromptDialog extends StatefulWidget {
  const _ViewerPromptDialog({
    required this.title,
    required this.labelText,
    required this.confirmLabel,
    this.description,
    this.initialValue = '',
    this.obscureText = false,
    this.keyboardType,
  });

  final String title;
  final String? description;
  final String labelText;
  final String confirmLabel;
  final String initialValue;
  final bool obscureText;
  final TextInputType? keyboardType;

  @override
  State<_ViewerPromptDialog> createState() => _ViewerPromptDialogState();
}

class _ViewerPromptDialogState extends State<_ViewerPromptDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.description != null) ...[
            Text(widget.description!),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _ctrl,
            obscureText: widget.obscureText,
            keyboardType: widget.keyboardType,
            autofocus: true,
            decoration: InputDecoration(labelText: widget.labelText),
            onSubmitted: (v) => Navigator.of(context).pop(v),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
