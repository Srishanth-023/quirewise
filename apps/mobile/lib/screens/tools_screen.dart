import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../models/mobile_models.dart';
import '../state/app_providers.dart';
import '../theme/ink_paper_theme.dart';

class ToolsScreen extends ConsumerStatefulWidget {
  const ToolsScreen({super.key});

  @override
  ConsumerState<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends ConsumerState<ToolsScreen> {
  String _search = '';
  bool _onlyAvailable = false;
  ToolEntry? _selectedTool;
  final Set<String> _favoriteIds = {'merge', 'compress', 'protect'};

  static const _synonyms = <String, List<String>>{
    'merge': ['combine', 'join', 'append'],
    'split-ranges': ['separate', 'divide', 'burst', 'split'],
    'compress': ['shrink', 'reduce', 'smaller', 'optimize'],
    'rotate': ['turn', 'orientation', 'landscape'],
    'protect': ['encrypt', 'password', 'lock'],
    'unlock': ['decrypt', 'remove password'],
    'redact': ['black out', 'censor', 'sanitize'],
    'ocr': ['searchable', 'recognize text', 'scan text'],
    'watermark': ['stamp', 'overlay'],
    'extract-pages': ['pull pages', 'keep pages'],
    'remove-pages': ['delete pages', 'drop pages'],
  };

  bool _matchesQuery(ToolEntry tool, String q) {
    if (tool.displayName.toLowerCase().contains(q) ||
        tool.id.toLowerCase().contains(q) ||
        tool.label.toLowerCase().contains(q) ||
        tool.groupDisplayName.toLowerCase().contains(q)) {
      return true;
    }
    final syns = _synonyms[tool.id];
    if (syns == null) return false;
    return syns.any((s) => s.contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final c = context.inkColors;
    final theme = Theme.of(context);

    final filtered = state.tools.where((tool) {
      if (_onlyAvailable && !tool.isAvailable) return false;
      if (_search.isEmpty) return true;
      return _matchesQuery(tool, _search.toLowerCase());
    }).toList();

    final grouped = <String, List<ToolEntry>>{};
    for (final t in filtered) {
      grouped.putIfAbsent(t.groupDisplayName, () => []).add(t);
    }

    final availableCount = state.tools.where((t) => t.isAvailable).length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final activeDetail =
            _selectedTool != null &&
                filtered.any((t) => t.id == _selectedTool!.id)
            ? _selectedTool!
            : (filtered.isNotEmpty ? filtered.first : null);

        final listPane = CustomScrollView(
          slivers: [
            SliverAppBar(
              floating: true,
              title: const Text('Tools'),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(98),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        decoration: InputDecoration(
                          hintText:
                              'Search ${state.tools.length} tools, like combine or lock',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          isDense: true,
                        ),
                        onChanged: (v) => setState(() => _search = v.trim()),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Flexible(
                            child: FilterChip(
                              label: Text(
                                'Ready on Android ($availableCount)',
                                overflow: TextOverflow.ellipsis,
                              ),
                              selected: _onlyAvailable,
                              onSelected: (v) =>
                                  setState(() => _onlyAvailable = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${filtered.length} shown',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: c.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (filtered.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: Text('No matching tools found.')),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverList.builder(
                  itemCount: grouped.length,
                  itemBuilder: (context, idx) {
                    final groupName = grouped.keys.elementAt(idx);
                    final items = grouped[groupName]!;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              groupName,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          const SizedBox(height: 4),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: c.border, width: 1),
                              ),
                            ),
                            child: Column(
                              children: [
                                for (var i = 0; i < items.length; i++) ...[
                                  _ToolRow(
                                    tool: items[i],
                                    selected:
                                        wide && activeDetail?.id == items[i].id,
                                    isFavorite: _favoriteIds.contains(
                                      items[i].id,
                                    ),
                                    onToggleFavorite: () => setState(() {
                                      if (!_favoriteIds.add(items[i].id)) {
                                        _favoriteIds.remove(items[i].id);
                                      }
                                    }),
                                    onTap: () {
                                      if (wide) {
                                        setState(
                                          () => _selectedTool = items[i],
                                        );
                                      } else {
                                        _handleToolTap(context, items[i]);
                                      }
                                    },
                                  ),
                                  if (i < items.length - 1)
                                    const Divider(height: 1),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        );

        if (!wide) return listPane;

        return Row(
          children: [
            Expanded(flex: 5, child: listPane),
            VerticalDivider(width: 1, thickness: 1, color: c.border),
            Expanded(
              flex: 4,
              child: activeDetail == null
                  ? const Center(
                      child: Text('Select a tool to inspect details.'),
                    )
                  : _ToolDetailPane(
                      tool: activeDetail,
                      onOpen: () => _handleToolTap(context, activeDetail),
                    ),
            ),
          ],
        );
      },
    );
  }

  void _handleToolTap(BuildContext context, ToolEntry tool) {
    if (tool.isAvailable) {
      context.push('/tool/${tool.id}');
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) {
        final c = sheetCtx.inkColors;
        final isOnDemand =
            tool.availability.status == ToolAvailabilityStatus.onDemand;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isOnDemand
                        ? Icons.extension_outlined
                        : Icons.desktop_windows_outlined,
                    color: c.warning,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tool.displayName,
                      style: Theme.of(sheetCtx).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                tool.availability.reason ??
                    (isOnDemand
                        ? 'This capability requires an optional native or Android platform adapter.'
                        : 'This capability depends on external desktop software not available on Android.'),
                style: Theme.of(
                  sheetCtx,
                ).textTheme.bodyMedium?.copyWith(color: c.textMuted),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ToolRow extends StatelessWidget {
  const _ToolRow({
    required this.tool,
    required this.onTap,
    this.selected = false,
    this.isFavorite = false,
    this.onToggleFavorite,
  });

  final ToolEntry tool;
  final VoidCallback onTap;
  final bool selected;
  final bool isFavorite;
  final VoidCallback? onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final c = context.inkColors;
    final theme = Theme.of(context);
    final (badgeText, badgeColor) = switch (tool.availability.status) {
      ToolAvailabilityStatus.available => ('Ready', c.success),
      ToolAvailabilityStatus.onDemand => ('Optional', c.warning),
      ToolAvailabilityStatus.desktopOnly => ('Desktop', c.textMuted),
    };

    return ListTile(
      selected: selected,
      selectedTileColor: c.accentSurface,
      minVerticalPadding: 10,
      title: Text(tool.displayName),
      subtitle: Text(
        tool.isMultiFile
            ? 'Works on several files together'
            : 'Works on one file at a time',
        style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onToggleFavorite != null)
            IconButton(
              constraints: const BoxConstraints(
                minWidth: InkPaperSpacing.minTouchTarget,
                minHeight: InkPaperSpacing.minTouchTarget,
              ),
              tooltip: isFavorite ? 'Unpin tool' : 'Pin tool',
              icon: Icon(
                isFavorite ? Icons.star : Icons.star_border,
                size: 18,
                color: isFavorite ? c.accent : c.textMuted,
              ),
              onPressed: onToggleFavorite,
            ),
          if (!tool.isAvailable) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
              ),
              child: Text(
                badgeText,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: badgeColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Icon(
            tool.isAvailable ? Icons.chevron_right : Icons.info_outline,
            color: c.textMuted,
            size: 18,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}

class _ToolDetailPane extends StatelessWidget {
  const _ToolDetailPane({required this.tool, required this.onOpen});

  final ToolEntry tool;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.inkColors;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tool.displayName, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(
            tool.groupDisplayName,
            style: theme.textTheme.bodyMedium?.copyWith(color: c.textMuted),
          ),
          const SizedBox(height: 12),
          Text(
            tool.isMultiFile
                ? 'Accepts multiple documents in queue order and stages non-destructive outputs.'
                : 'Runs per selected PDF inside the isolated Android worker process.',
            style: theme.textTheme.bodyMedium?.copyWith(color: c.textMuted),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: onOpen,
            icon: Icon(
              tool.isAvailable ? Icons.play_arrow_outlined : Icons.info_outline,
            ),
            label: Text(
              tool.isAvailable ? 'Configure & Run' : 'View Availability',
            ),
          ),
        ],
      ),
    );
  }
}
