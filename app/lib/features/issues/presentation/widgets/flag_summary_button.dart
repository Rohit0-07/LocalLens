import 'package:flutter/material.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../domain/flag_summary.dart';

class FlagSummaryButton extends StatelessWidget {
  const FlagSummaryButton({super.key, required this.summary});

  final FlagSummary summary;

  @override
  Widget build(BuildContext context) {
    if (summary.total == 0) return const SizedBox.shrink();
    final title = context.tr('flag_reasons');
    return TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onErrorContainer,
        backgroundColor: Theme.of(context).colorScheme.errorContainer,
      ),
      icon: const Icon(Icons.flag_rounded, size: 18),
      label: Text('${summary.total} · $title'),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              for (final entry in summary.counts.entries)
                ListTile(
                  title: Text(context.tr(FlagSummary.labels[entry.key]!)),
                  trailing: Text(
                    '${entry.value}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
