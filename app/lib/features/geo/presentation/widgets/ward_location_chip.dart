import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../providers/geo_providers.dart';

/// Presentational ward-location indicator.
///
/// Takes the resolved [WardLocationState] via the constructor and does NOT
/// watch any provider itself; surfaces watch `wardLocationProvider` and pass
/// the state in. Informational only — never blocks or disables surrounding
/// UI.
class WardLocationChip extends StatelessWidget {
  const WardLocationChip({
    super.key,
    required this.state,
    this.compact = false,
  });

  final WardLocationState state;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final chip = switch (state) {
      WardLocationLoading() => _StaticChip(
        key: Key('wardLocationLoading'),
        text: 'Locating…',
        compact: compact,
      ),
      WardLocationUnavailable() => _StaticChip(
        key: Key('wardLocationUnavailable'),
        icon: Icons.location_off_outlined,
        text: 'Location unavailable',
        compact: compact,
      ),
      WardLocationSuccess(place: 'Outside coverage') => _StaticChip(
        key: Key('wardLocationOutsideCoverage'),
        icon: Icons.explore_outlined,
        text: 'Outside coverage',
        compact: compact,
      ),
      WardLocationSuccess(:final place, :final code, :final wardSlug) =>
        ActionChip(
          key: const Key('wardLocationChip'),
          avatar: Icon(Icons.place_outlined, size: compact ? 16 : null),
          tooltip: compact ? place : null,
          label: compact
              ? Text(
                  code.isEmpty ? place : '$code · $place',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              : Text(code.isEmpty ? place : '$place · $code'),
          onPressed: wardSlug == null
              ? null
              : () => context.push(
                  wardSlug.startsWith('admin:') ||
                          wardSlug.startsWith('electoral:')
                      ? RoutePaths.wards
                      : RoutePaths.wardDetailFor(wardSlug),
                ),
        ),
    };
    if (!compact) return chip;
    return ChipTheme(
      data: ChipTheme.of(context).copyWith(
        padding: EdgeInsets.zero,
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        side: BorderSide.none,
        backgroundColor: Colors.transparent,
        labelStyle: Theme.of(context).textTheme.labelMedium,
      ),
      child: chip,
    );
  }
}

/// Non-interactive chip used for the loading / unavailable / outside-coverage
/// states.
class _StaticChip extends StatelessWidget {
  const _StaticChip({
    super.key,
    this.icon,
    required this.text,
    required this.compact,
  });

  final IconData? icon;
  final String text;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final chip = Chip(
      avatar: icon == null ? null : Icon(icon, size: 18),
      label: Text(
        text,
        maxLines: compact ? 1 : null,
        overflow: compact ? TextOverflow.ellipsis : null,
      ),
    );
    return compact ? Tooltip(message: text, child: chip) : chip;
  }
}
