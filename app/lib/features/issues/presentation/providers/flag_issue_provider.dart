import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_exceptions.dart';
import '../../../../core/network/network_providers.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../domain/flag_summary.dart';

enum FlagResult { submitted, duplicate, limited, failed }

/// Only successful submissions for the current account and API origin are
/// retained. A feed refresh supplies the authoritative counts across devices.
final flagIssueNotifierProvider =
    StateNotifierProvider<FlagIssueNotifier, Map<int, FlagSummary>>((ref) {
      final session = ref.watch(sessionProvider);
      return FlagIssueNotifier(
        ref.watch(apiClientProvider),
        canFlag: session != null && !session.isGuest,
      );
    });

class FlagIssueNotifier extends StateNotifier<Map<int, FlagSummary>> {
  FlagIssueNotifier(this._client, {required this.canFlag}) : super(const {});

  final ApiClient _client;
  final bool canFlag;
  final _pending = <int>{};

  Future<FlagResult> submitFlag(
    int issueId,
    String category,
    String details,
  ) async {
    if (!canFlag || !_pending.add(issueId)) return FlagResult.failed;
    try {
      if (state[issueId]?.hasFlagged == true) return FlagResult.duplicate;
      final data = await _client.postJson(
        '/issues/$issueId/flag',
        body: {'category': category, 'details': details.trim()},
      );
      if (!mounted) return FlagResult.failed;
      final summary = FlagSummary.fromJson(
        data['flag_summary'] as Map<String, dynamic>?,
      );
      state = {...state, issueId: summary};
      return FlagResult.submitted;
    } on ApiServerException catch (error) {
      if (!mounted) return FlagResult.failed;
      if (error.code == 'duplicate_flag') {
        state = {...state, issueId: const FlagSummary(hasFlagged: true)};
        return FlagResult.duplicate;
      }
      if (error.statusCode == 429) return FlagResult.limited;
      return FlagResult.failed;
    } catch (_) {
      return FlagResult.failed;
    } finally {
      _pending.remove(issueId);
    }
  }
}

FlagSummary watchFlags(WidgetRef ref, int issueId, FlagSummary feed) {
  final posted = ref.watch(
    flagIssueNotifierProvider.select((flags) => flags[issueId]),
  );
  if (posted == null) return feed;
  return FlagSummary(
    counts: posted.total > feed.total ? posted.counts : feed.counts,
    hasFlagged: posted.hasFlagged || feed.hasFlagged,
  );
}
