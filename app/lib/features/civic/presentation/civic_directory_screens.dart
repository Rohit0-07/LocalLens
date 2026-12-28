import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/app_strings.dart';
import '../data/civic_directory_providers.dart';

class CivicWardsScreen extends ConsumerStatefulWidget {
  const CivicWardsScreen({super.key});

  @override
  ConsumerState<CivicWardsScreen> createState() => _CivicWardsScreenState();
}

class _CivicWardsScreenState extends ConsumerState<CivicWardsScreen> {
  String _kind = 'electoral';
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final wards = ref.watch(civicWardsProvider(_kind));
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('wards_directory_title'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'electoral',
                      label: Text(context.tr('civic_electoral')),
                    ),
                    ButtonSegment(
                      value: 'admin',
                      label: Text(context.tr('civic_administrative')),
                    ),
                  ],
                  selected: {_kind},
                  onSelectionChanged: (value) =>
                      setState(() => _kind = value.single),
                ),
                const SizedBox(height: 12),
                TextField(
                  decoration: InputDecoration(
                    hintText: context.tr('civic_search_wards'),
                  ),
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                ),
              ],
            ),
          ),
          Expanded(
            child: wards.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => _DirectoryRetry(
                onTap: () => ref.invalidate(civicWardsProvider(_kind)),
              ),
              data: (data) {
                final matching = data
                    .where((ward) => ward.name.toLowerCase().contains(_query) ||
                        ward.code.toLowerCase().contains(_query))
                    .toList();
                if (matching.isEmpty)
                  return Center(child: Text(context.tr('civic_no_results')));
                return ListView.builder(
                  itemCount: matching.length,
                  itemBuilder: (context, index) {
                    final ward = matching[index];
                    return ListTile(
                      title: Text(ward.name),
                      subtitle: ward.mapped
                          ? null
                          : Text(context.tr('civic_boundary_pending')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => OfficialsSearchScreen(ward: ward),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class OfficialsSearchScreen extends ConsumerStatefulWidget {
  const OfficialsSearchScreen({super.key, this.ward});

  final CivicWard? ward;

  @override
  ConsumerState<OfficialsSearchScreen> createState() =>
      _OfficialsSearchScreenState();
}

class _OfficialsSearchScreenState extends ConsumerState<OfficialsSearchScreen> {
  Timer? _searchTimer;
  String _query = '';
  String _category = '';
  String _wardCode = '';
  int _page = 0;

  @override
  void dispose() {
    _searchTimer?.cancel();
    super.dispose();
  }

  void _updateSearch(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(
      const Duration(milliseconds: 350),
      () => setState(() {
        _query = value.trim();
        _page = 0;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final search = civicOfficialSearchProvider((
      query: _query,
      ward: widget.ward?.id ?? (_wardCode.isEmpty ? null : _wardCode),
      category: _category.isEmpty ? null : _category,
      page: _page,
    ));
    final offices = ref.watch(search);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('civic_officials'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.ward case final ward?) Text(ward.name),
                TextField(
                  key: const Key('officialDirectoryQuery'),
                  decoration: InputDecoration(
                    hintText: context.tr('civic_search_officials'),
                  ),
                  onChanged: _updateSearch,
                ),
                if (widget.ward == null) ...[
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('officialDirectoryWard'),
                    decoration: InputDecoration(
                      hintText: context.tr('civic_filter_ward'),
                    ),
                    textInputAction: TextInputAction.search,
                    onSubmitted: (value) => setState(() {
                      _wardCode = value.trim();
                      _page = 0;
                    }),
                  ),
                ],
                const SizedBox(height: 8),
                TextField(
                  decoration: InputDecoration(
                    hintText: context.tr('civic_filter_category'),
                  ),
                  onSubmitted: (value) => setState(() {
                    _category = value.trim();
                    _page = 0;
                  }),
                ),
              ],
            ),
          ),
          Expanded(
            child: offices.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) =>
                  _DirectoryRetry(onTap: () => ref.invalidate(search)),
              data: (data) => Column(
                children: [
                  Expanded(
                    child: data.isEmpty
                        ? Center(child: Text(context.tr('civic_no_results')))
                        : ListView.builder(
                            itemCount: data.length,
                            itemBuilder: (context, index) =>
                                _OfficialTile(official: data[index]),
                          ),
                  ),
                  if (_page > 0 || data.length == civicPageSize)
                    SafeArea(
                      top: false,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          IconButton(
                            tooltip: context.tr('civic_previous_page'),
                            onPressed: _page == 0
                                ? null
                                : () => setState(() => _page--),
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Text('${_page + 1}'),
                          IconButton(
                            tooltip: context.tr('civic_next_page'),
                            onPressed: data.length < civicPageSize
                                ? null
                                : () => setState(() => _page++),
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class IssueOfficialTags extends ConsumerWidget {
  const IssueOfficialTags({super.key, required this.issueId});

  final int issueId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final officials = ref
        .watch(civicIssueOfficialsProvider(issueId))
        .valueOrNull;
    if (officials == null || officials.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              context.tr('civic_issue_officials'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          for (final official in officials) _OfficialTile(official: official),
        ],
      ),
    );
  }
}

class _OfficialTile extends StatelessWidget {
  const _OfficialTile({required this.official});

  final CivicOfficial official;

  @override
  Widget build(BuildContext context) {
    final coverage = official.coverage;
    final label = switch (official.role) {
      'administrative' => context.tr('civic_administrative'),
      'electoral' => context.tr('civic_electoral'),
      _ => official.department,
    };
    final code = coverage?.split(':').last;
    return ListTile(
      title: Text(official.name ?? official.title),
      subtitle: Text(
        [
          if (official.name != null) official.title,
          code == null ? label : '$label · $code',
        ].join('\n'),
      ),
    );
  }
}

class _DirectoryRetry extends StatelessWidget {
  const _DirectoryRetry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Center(
    child: OutlinedButton(
      onPressed: onTap,
      child: Text(context.tr('action_retry')),
    ),
  );
}
