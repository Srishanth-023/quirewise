import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../models/mobile_models.dart';
import '../state/app_providers.dart';
import '../theme/ink_paper_theme.dart';
import 'tool_execution_screen.dart';

enum _CanvasAction { freehand, highlight, note, redactBox }

class CanvasEditorScreen extends ConsumerStatefulWidget {
  const CanvasEditorScreen({
    super.key,
    required this.mode,
    required this.filePath,
  });

  /// `'annotate'` or `'redact'`.
  final String mode;
  final String filePath;

  @override
  ConsumerState<CanvasEditorScreen> createState() => _CanvasEditorScreenState();
}

class _CanvasEditorScreenState extends ConsumerState<CanvasEditorScreen> {
  InspectReport? _report;
  RenderedPageThumb? _thumb;
  int _pageIndex = 0;
  bool _loading = true;
  bool _running = false;
  String? _error;
  ExecutionJob? _resultJob;

  late _CanvasAction _activeAction;
  String _selectedColor = '#B71F37';

  // Normalized strokes [0..1] for current page
  final List<_NormStroke> _strokes = [];
  List<Offset>? _currentStroke;

  // Normalized rectangles [0..1] for highlight or redaction
  final List<Rect> _boxes = [];
  Offset? _boxDragStart;
  Offset? _boxDragEnd;

  // Normalized notes [0..1]
  final List<_NormNote> _notes = [];

  @override
  void initState() {
    super.initState();
    _activeAction = widget.mode == 'redact'
        ? _CanvasAction.redactBox
        : _CanvasAction.freehand;
    if (widget.mode == 'redact') {
      _selectedColor = '#000000';
    }
    Future.microtask(_load);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final controller = ref.read(appControllerProvider.notifier);
      final report = await controller.inspectDocument(widget.filePath);
      if (!mounted) return;
      if (report.locked) {
        setState(() {
          _report = report;
          _loading = false;
          _error = 'Unlock this PDF in Viewer before editing or redacting.';
        });
        return;
      }
      setState(() => _report = report);
      await _renderPage(_pageIndex);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _renderPage(int pageIdx) async {
    setState(() => _loading = true);
    try {
      final thumb = await ref.read(platformProvider).renderPageThumb(
            filePath: widget.filePath,
            pageZeroBased: pageIdx,
            maxEdge: 1400,
          );
      if (mounted) {
        setState(() {
          _pageIndex = pageIdx;
          _thumb = thumb;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Offset _clampNorm(Offset local, Size size) {
    if (size.width <= 0 || size.height <= 0) return Offset.zero;
    return Offset(
      (local.dx / size.width).clamp(0.0, 1.0),
      (local.dy / size.height).clamp(0.0, 1.0),
    );
  }

  Future<void> _handleTapDown(Offset localPos, Size size) async {
    if (_activeAction != _CanvasAction.note) return;
    final norm = _clampNorm(localPos, size);
    final entered = await showDialog<String>(
      context: context,
      builder: (_) => const _StickyNoteDialog(),
    );
    if (entered != null && entered.isNotEmpty && mounted) {
      setState(() {
        _notes.add(_NormNote(at: norm, text: entered, color: '#FFD54F'));
      });
    }
  }

  void _undo() {
    setState(() {
      if (_activeAction == _CanvasAction.freehand && _strokes.isNotEmpty) {
        _strokes.removeLast();
      } else if ((_activeAction == _CanvasAction.highlight ||
              _activeAction == _CanvasAction.redactBox) &&
          _boxes.isNotEmpty) {
        _boxes.removeLast();
      } else if (_activeAction == _CanvasAction.note && _notes.isNotEmpty) {
        _notes.removeLast();
      } else if (_strokes.isNotEmpty) {
        _strokes.removeLast();
      } else if (_boxes.isNotEmpty) {
        _boxes.removeLast();
      } else if (_notes.isNotEmpty) {
        _notes.removeLast();
      }
    });
  }

  Future<void> _applyChanges() async {
    final state = ref.read(appControllerProvider);
    final controller = ref.read(appControllerProvider.notifier);
    final targetToolId = widget.mode == 'redact' ? 'redact' : 'annotate';
    ToolEntry? tool;
    for (final t in state.tools) {
      if (t.id == targetToolId) {
        tool = t;
        break;
      }
    }
    if (tool == null) {
      setState(() => _error = 'Tool $targetToolId unavailable.');
      return;
    }

    final pageNum = _pageIndex + 1;
    late final Map<String, dynamic> options;

    if (widget.mode == 'redact') {
      if (_boxes.isEmpty) {
        setState(() => _error = 'Drag one or more redaction boxes over text to remove.');
        return;
      }
      options = {
        'areas': _boxes
            .map((r) => {
                  'page': pageNum,
                  'region': {
                    'x': r.left,
                    'y': r.top,
                    'width': r.width.clamp(0.01, 1.0 - r.left),
                    'height': r.height.clamp(0.01, 1.0 - r.top),
                  },
                })
            .toList(),
        'fill_color': '#000000',
        'strip_metadata': true,
      };
    } else {
      final annotations = <Map<String, dynamic>>[];
      if (_strokes.isNotEmpty) {
        annotations.add({
          'kind': 'freehand',
          'page': pageNum,
          'strokes': _strokes
              .map((s) => s.points
                  .map((p) => {'x': p.dx, 'y': p.dy})
                  .toList(growable: false))
              .toList(growable: false),
          'color': _selectedColor,
          'width_pt': 2.5,
        });
      }
      if (_boxes.isNotEmpty) {
        annotations.add({
          'kind': 'highlight',
          'page': pageNum,
          'regions': _boxes
              .map((r) => {
                    'x': r.left,
                    'y': r.top,
                    'width': r.width.clamp(0.01, 1.0 - r.left),
                    'height': r.height.clamp(0.01, 1.0 - r.top),
                  })
              .toList(),
          'color': '#FFEB3B',
        });
      }
      for (final n in _notes) {
        annotations.add({
          'kind': 'note',
          'page': pageNum,
          'at': {'x': n.at.dx, 'y': n.at.dy},
          'text': n.text,
          'color': n.color,
        });
      }
      if (annotations.isEmpty) {
        setState(() => _error = 'Draw a stroke, highlight box, or sticky note first.');
        return;
      }
      options = {'annotations': annotations};
    }

    setState(() {
      _running = true;
      _error = null;
    });

    final docName = widget.filePath.split(RegExp(r'[/\\]')).last;
    final inputDoc = PickedDocument(
      path: widget.filePath,
      name: docName,
      sizeBytes: _report?.fileSize ?? 0,
      report: _report,
    );

    final job = await controller.executeTool(
      tool: tool,
      options: options,
      inputs: [inputDoc],
    );
    if (!mounted) return;
    setState(() {
      _running = false;
      _resultJob = job;
      if (job.status == JobRunStatus.failed) {
        _error = '${job.errorCode ?? 'ERROR'}: ${job.errorMessage ?? 'Operation failed'}';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.inkColors;
    final pageCount = _report?.pageCount ?? 1;
    final isRedact = widget.mode == 'redact';
    final aspectRatio = (_thumb != null && _thumb!.height > 0)
        ? _thumb!.width / _thumb!.height
        : 612.0 / 792.0;

    return Scaffold(
      appBar: AppBar(
        title: Text(isRedact ? 'Redaction Canvas' : 'Touch Annotate & Sign'),
        actions: [
          IconButton(
            tooltip: 'Undo',
            onPressed: _undo,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: 'Clear All',
            onPressed: () => setState(() {
              _strokes.clear();
              _boxes.clear();
              _notes.clear();
            }),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: Column(
        children: [
          if (!isRedact)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: c.surface,
                border: Border(bottom: BorderSide(color: c.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SegmentedButton<_CanvasAction>(
                      segments: const [
                        ButtonSegment(
                          value: _CanvasAction.freehand,
                          icon: Icon(Icons.gesture, size: 16),
                          label: Text('Draw'),
                        ),
                        ButtonSegment(
                          value: _CanvasAction.highlight,
                          icon: Icon(Icons.highlight_outlined, size: 16),
                          label: Text('Highlight'),
                        ),
                        ButtonSegment(
                          value: _CanvasAction.note,
                          icon: Icon(Icons.sticky_note_2_outlined, size: 16),
                          label: Text('Note'),
                        ),
                      ],
                      selected: {_activeAction},
                      onSelectionChanged: (s) =>
                          setState(() => _activeAction = s.first),
                    ),
                  ),
                  const SizedBox(width: 8),
                  for (final hex in const ['#B71F37', '#111827', '#1D4ED8'])
                    GestureDetector(
                      onTap: () => setState(() => _selectedColor = hex),
                      child: Container(
                        width: 24,
                        height: 24,
                        margin: const EdgeInsets.only(left: 6),
                        decoration: BoxDecoration(
                          color: _parseHexColor(hex),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _selectedColor == hex ? c.accent : c.border,
                            width: _selectedColor == hex ? 2.5 : 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (_error != null)
            Container(
              width: double.infinity,
              color: c.accentSurface,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(_error!, style: TextStyle(color: c.danger)),
            ),
          Expanded(
            child: _resultJob != null && _resultJob!.outputs.isNotEmpty
                ? ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      StagedOutputsSection(
                        job: _resultJob!,
                        onChainOutput: (out) {
                          context.pushReplacement(
                            '/viewer?path=${Uri.encodeComponent(out.path)}',
                          );
                        },
                      ),
                    ],
                  )
                : _loading || _thumb == null
                    ? const Center(child: CircularProgressIndicator())
                    : Container(
                        color: c.surface2,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.all(14),
                        child: AspectRatio(
                          aspectRatio: aspectRatio,
                          child: LayoutBuilder(
                            builder: (ctx, constraints) {
                              final size = Size(
                                constraints.maxWidth,
                                constraints.maxHeight,
                              );
                              return GestureDetector(
                                onTapDown: (d) =>
                                    _handleTapDown(d.localPosition, size),
                                onPanStart: (d) {
                                  final norm = _clampNorm(d.localPosition, size);
                                  setState(() {
                                    if (_activeAction == _CanvasAction.freehand) {
                                      _currentStroke = [norm];
                                    } else if (_activeAction ==
                                            _CanvasAction.highlight ||
                                        _activeAction ==
                                            _CanvasAction.redactBox) {
                                      _boxDragStart = norm;
                                      _boxDragEnd = norm;
                                    }
                                  });
                                },
                                onPanUpdate: (d) {
                                  final norm = _clampNorm(d.localPosition, size);
                                  setState(() {
                                    if (_activeAction == _CanvasAction.freehand &&
                                        _currentStroke != null) {
                                      _currentStroke!.add(norm);
                                    } else if (_boxDragStart != null) {
                                      _boxDragEnd = norm;
                                    }
                                  });
                                },
                                onPanEnd: (_) {
                                  setState(() {
                                    if (_activeAction == _CanvasAction.freehand &&
                                        _currentStroke != null &&
                                        _currentStroke!.length >= 2) {
                                      _strokes.add(_NormStroke(
                                        points: _currentStroke!,
                                        color: _selectedColor,
                                      ));
                                    } else if (_boxDragStart != null &&
                                        _boxDragEnd != null) {
                                      final rect = Rect.fromPoints(
                                        _boxDragStart!,
                                        _boxDragEnd!,
                                      );
                                      if (rect.width > 0.01 &&
                                          rect.height > 0.01) {
                                        _boxes.add(rect);
                                      }
                                    }
                                    _currentStroke = null;
                                    _boxDragStart = null;
                                    _boxDragEnd = null;
                                  });
                                },
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: c.paper,
                                    border: Border.all(color: c.border, width: 1),
                                  ),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Image.memory(
                                        _thumb!.pngBytes,
                                        fit: BoxFit.fill,
                                      ),
                                      CustomPaint(
                                        painter: _OverlayPainter(
                                          strokes: _strokes,
                                          activeStroke: _currentStroke,
                                          activeColor: _selectedColor,
                                          boxes: _boxes,
                                          activeBox: (_boxDragStart != null &&
                                                  _boxDragEnd != null)
                                              ? Rect.fromPoints(
                                                  _boxDragStart!,
                                                  _boxDragEnd!,
                                                )
                                              : null,
                                          isRedact: isRedact,
                                          notes: _notes,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(top: BorderSide(color: c.border)),
            ),
            child: Row(
              children: [
                if (pageCount > 1) ...[
                  IconButton(
                    onPressed: _pageIndex > 0
                        ? () => _renderPage(_pageIndex - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text('Page ${_pageIndex + 1}/$pageCount'),
                  IconButton(
                    onPressed: _pageIndex < pageCount - 1
                        ? () => _renderPage(_pageIndex + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ] else
                  Text(
                    isRedact
                        ? 'Drag black boxes on content to permanently remove'
                        : 'Draw or highlight directly on Page 1',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: c.textMuted),
                  ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: _running ? null : _applyChanges,
                  icon: _running
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: c.onAccent,
                          ),
                        )
                      : Icon(isRedact ? Icons.security : Icons.check),
                  label: Text(isRedact ? 'Apply Redaction' : 'Apply Annotations'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Color _parseHexColor(String hex) {
  final clean = hex.replaceFirst('#', '');
  if (clean.length == 6) {
    return Color(int.parse('FF$clean', radix: 16));
  }
  return const Color(0xFFB71F37);
}

class _NormStroke {
  const _NormStroke({required this.points, required this.color});
  final List<Offset> points;
  final String color;
}

class _NormNote {
  const _NormNote({required this.at, required this.text, required this.color});
  final Offset at;
  final String text;
  final String color;
}

class _OverlayPainter extends CustomPainter {
  const _OverlayPainter({
    required this.strokes,
    required this.activeStroke,
    required this.activeColor,
    required this.boxes,
    required this.activeBox,
    required this.isRedact,
    required this.notes,
  });

  final List<_NormStroke> strokes;
  final List<Offset>? activeStroke;
  final String activeColor;
  final List<Rect> boxes;
  final Rect? activeBox;
  final bool isRedact;
  final List<_NormNote> notes;

  void _paintStroke(Canvas canvas, Size size, List<Offset> pts, Color color) {
    if (pts.length < 2) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()..moveTo(pts.first.dx * size.width, pts.first.dy * size.height);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx * size.width, pts[i].dy * size.height);
    }
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final boxPaint = Paint()
      ..color = isRedact
          ? Colors.black.withValues(alpha: 0.78)
          : const Color(0xFFFFEB3B).withValues(alpha: 0.42);
    for (final b in boxes) {
      canvas.drawRect(
        Rect.fromLTRB(
          b.left * size.width,
          b.top * size.height,
          b.right * size.width,
          b.bottom * size.height,
        ),
        boxPaint,
      );
    }
    if (activeBox != null) {
      canvas.drawRect(
        Rect.fromLTRB(
          activeBox!.left * size.width,
          activeBox!.top * size.height,
          activeBox!.right * size.width,
          activeBox!.bottom * size.height,
        ),
        boxPaint,
      );
    }
    for (final s in strokes) {
      _paintStroke(canvas, size, s.points, _parseHexColor(s.color));
    }
    if (activeStroke != null) {
      _paintStroke(canvas, size, activeStroke!, _parseHexColor(activeColor));
    }
    for (final n in notes) {
      final center = Offset(n.at.dx * size.width, n.at.dy * size.height);
      canvas.drawCircle(center, 11, Paint()..color = const Color(0xFFFFD54F));
      canvas.drawCircle(
        center,
        11,
        Paint()
          ..color = const Color(0xFF8A5A00)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OverlayPainter oldDelegate) => true;
}

class _StickyNoteDialog extends StatefulWidget {
  const _StickyNoteDialog();

  @override
  State<_StickyNoteDialog> createState() => _StickyNoteDialogState();
}

class _StickyNoteDialogState extends State<_StickyNoteDialog> {
  final TextEditingController _textCtrl = TextEditingController();

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Sticky Note'),
      content: TextField(
        controller: _textCtrl,
        autofocus: true,
        maxLines: 3,
        decoration: const InputDecoration(hintText: 'Comment text...'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_textCtrl.text.trim()),
          child: const Text('Place Note'),
        ),
      ],
    );
  }
}
