import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/mobile_models.dart';
import '../state/app_providers.dart';
import '../theme/ink_paper_theme.dart';
import 'tool_execution_screen.dart';

class JobsScreen extends ConsumerWidget {
  const JobsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = ref.watch(appControllerProvider).jobs;
    final c = context.inkColors;
    final theme = Theme.of(context);

    return CustomScrollView(
      slivers: [
        const SliverAppBar(
          floating: true,
          title: Text('Jobs'),
        ),
        if (jobs.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.work_history_outlined, size: 40, color: c.textMuted),
                    const SizedBox(height: 12),
                    Text('No PDF jobs yet', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 6),
                    Text(
                      'Completed tools stage verified outputs here so you can download or share them anytime.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(color: c.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverList.builder(
              itemCount: jobs.length,
              itemBuilder: (context, idx) {
                final job = jobs[idx];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Card(
                        child: ListTile(
                          leading: switch (job.status) {
                            JobRunStatus.running => const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            JobRunStatus.succeeded =>
                              Icon(Icons.check_circle_outline, color: c.success),
                            JobRunStatus.failed =>
                              Icon(Icons.error_outline, color: c.danger),
                          },
                          title: Text(job.toolTitle),
                          subtitle: Text(
                            job.status == JobRunStatus.failed
                                ? '${job.errorCode ?? 'ERROR'}: ${job.errorMessage ?? ''}'
                                : '${job.outputs.length} staged output(s)',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: job.status == JobRunStatus.failed
                                  ? c.danger
                                  : c.textMuted,
                            ),
                          ),
                        ),
                      ),
                      if (job.outputs.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        StagedOutputsSection(job: job),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
