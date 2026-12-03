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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final c = context.inkColors;
    final theme = Theme.of(context);

    final filtered = state.tools.where((tool) {
      if (_onlyAvailable && !tool.isAvailable) return false;
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      return tool.displayName.toLowerCase().contains(q) ||
          tool.id.toLowerCase().contains(q) ||
          tool.label.toLowerCase().contains(q) ||
          tool.groupDisplayName.toLowerCase().contains(q);
    }).toList();

    final grouped = <String, List<ToolEntry>>{};
    for (final t in filtered) {
      grouped.putIfAbsent(t.groupDisplayName, () => []).add(t);
    }

    final availableCount =
        state.tools.where((t) => t.isAvailable).length;

    return CustomScrollView(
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
                    decoration: const InputDecoration(
                      hintText: 'Search all 68 capabilities...',
                      prefixIcon: Icon(Icons.search, size: 20),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _search = v.trim()),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      FilterChip(
                        label: Text('Ready on Android ($availableCount)'),
                        selected: _onlyAvailable,
                        onSelected: (v) => setState(() => _onlyAvailable = v),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${filtered.length} shown',
                        style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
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
            child: Center(
              child: Text('No matching tools found.'),
            ),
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
                      Text(
                        groupName.toUpperCase(),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: c.accent,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        child: Column(
                          children: [
                            for (var i = 0; i < items.length; i++) ...[
                              _ToolRow(
                                tool: items[i],
                                onTap: () => _handleToolTap(context, items[i]),
                              ),
                              if (i < items.length - 1) const Divider(height: 1),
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
                    isOnDemand ? Icons.extension_outlined : Icons.desktop_windows_outlined,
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
                style: Theme.of(sheetCtx).textTheme.bodyMedium?.copyWith(
                      color: c.textMuted,
                    ),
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
  const _ToolRow({required this.tool, required this.onTap});

  final ToolEntry tool;
  final VoidCallback onTap;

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
      title: Text(tool.displayName),
      subtitle: Text(
        tool.isMultiFile ? 'Combines multiple files' : 'Per-document operation',
        style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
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
