import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../auth/presentation/widgets/guest_guard.dart';
import '../../../feed/presentation/feed_providers.dart';
import '../../../reels/presentation/reels_providers.dart';
import '../../domain/flag_summary.dart';
import '../providers/flag_issue_provider.dart';

class FlagMenu extends ConsumerWidget {
  const FlagMenu({
    super.key,
    required this.issueId,
    required this.hasFlagged,
    required this.menuKey,
  });

  final int issueId;
  final bool hasFlagged;
  final Key menuKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      key: menuKey,
      icon: Icon(
        Icons.more_horiz_rounded,
        size: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      onSelected: (_) {
        final session = ref.read(sessionProvider);
        showDialog<void>(
          context: context,
          builder: (_) => session == null || session.isGuest
              ? const GuestGuard()
              : FlagIssueDialog(issueId: issueId),
        );
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          key: Key('flagIssueOption_$issueId'),
          enabled: !hasFlagged,
          value: 'flag',
          child: Row(
            children: [
              const Icon(
                Icons.flag_outlined,
                size: 18,
                color: AppColors.urgent,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  context.tr(hasFlagged ? 'flag_already' : 'flag_issue'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class FlagIssueDialog extends ConsumerStatefulWidget {
  const FlagIssueDialog({super.key, required this.issueId});
  final int issueId;

  @override
  ConsumerState<FlagIssueDialog> createState() => _FlagIssueDialogState();
}

class _FlagIssueDialogState extends ConsumerState<FlagIssueDialog> {
  String category = 'spam';
  final details = TextEditingController();
  bool busy = false;
  String? errorKey;

  @override
  void dispose() {
    details.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (busy) return;
    setState(() => busy = true);
    final result = await ref
        .read(flagIssueNotifierProvider.notifier)
        .submitFlag(widget.issueId, category, details.text);
    if (!mounted) return;
    if (result == FlagResult.submitted || result == FlagResult.duplicate) {
      if (result == FlagResult.duplicate) {
        // A previous response may have been lost. Reconcile the real categories.
        ref.invalidate(multiTypeFeedProvider);
        ref.invalidate(reelsProvider);
      }
      final message = context.tr(
        result == FlagResult.submitted ? 'flag_submitted' : 'flag_already',
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      Navigator.pop(context);
      return;
    }
    setState(() {
      busy = false;
      errorKey = result == FlagResult.limited ? 'flag_limited' : 'flag_failed';
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('flagIssueDialog'),
      scrollable: true,
      title: Text(context.tr('flag_issue_title')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButton<String>(
            key: const Key('flagCategorySelect'),
            value: category,
            isExpanded: true,
            items: [
              for (final entry in FlagSummary.labels.entries)
                DropdownMenuItem(
                  value: entry.key,
                  child: Text(context.tr(entry.value)),
                ),
            ],
            onChanged: busy
                ? null
                : (value) {
                    if (value != null) setState(() => category = value);
                  },
          ),
          TextField(
            key: const Key('flagDetailsInput'),
            controller: details,
            enabled: !busy,
            maxLength: 500,
            decoration: InputDecoration(
              hintText: context.tr('flag_details_hint'),
              errorText: errorKey == null ? null : context.tr(errorKey!),
              errorMaxLines: 3,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text(context.tr('action_cancel')),
        ),
        ElevatedButton(
          key: const Key('submitFlagButton'),
          onPressed: busy ? null : _submit,
          child: Text(context.tr('action_submit')),
        ),
      ],
    );
  }
}
