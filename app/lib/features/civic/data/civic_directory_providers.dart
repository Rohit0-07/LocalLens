import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/network/network_providers.dart';

class CivicWard {
  CivicWard.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      code = json['code'] as String,
      mapped = json['mapped'] as bool;

  final String id;
  final String name;
  final String code;
  final bool mapped;
}

class CivicOfficial {
  CivicOfficial.fromJson(Map<String, dynamic> json)
    : name = json['name'] as String?,
      title = json['title'] as String,
      department = json['department'] as String,
      coverage =
          (json['assigned_ward_id'] ?? json['ward_id'] ?? json['scope'])
              as String?,
      role = json['role'] as String;

  final String? name;
  final String title;
  final String department;
  final String? coverage;
  final String role;
}

class CivicBoundary {
  CivicBoundary.fromJson(Map<String, dynamic> json)
    : code = json['code'] as String,
      polygons = _decodePolygons(json['geometry'] as Map<String, dynamic>);

  final String code;
  final List<List<List<LatLng>>> polygons;

  static List<List<List<LatLng>>> _decodePolygons(
    Map<String, dynamic> geometry,
  ) {
    final coordinates = geometry['coordinates'] as List<dynamic>;
    final polygons = geometry['type'] == 'Polygon'
        ? [coordinates]
        : coordinates;
    return [
      for (final polygon in polygons)
        [
          for (final ring in polygon as List<dynamic>)
            [
              for (final point in ring as List<dynamic>)
                LatLng(
                  (point[1] as num).toDouble(),
                  (point[0] as num).toDouble(),
                ),
            ],
        ],
    ];
  }
}

final civicBoundariesProvider =
    FutureProvider.family<
      ({bool available, List<CivicBoundary> boundaries}),
      String
    >((ref, kind) async {
      final data =
          await ref
                  .watch(apiClientProvider)
                  .getJson('/geo/civic-boundaries', query: {'kind': kind})
              as Map<String, dynamic>;
      return (
        available: data['directory_available'] as bool,
        boundaries: [
          for (final row in data['boundaries'] as List<dynamic>)
            CivicBoundary.fromJson(row as Map<String, dynamic>),
        ],
      );
    });

typedef OfficialSearch = ({
  String query,
  String? ward,
  String? category,
  int page,
});
const civicPageSize = 20;

final civicWardsProvider = FutureProvider.autoDispose
    .family<List<CivicWard>, String>((ref, kind) async {
      final data =
          await ref
                  .watch(apiClientProvider)
                  .getJson('/search/officials/wards', query: {'kind': kind})
              as List<dynamic>;
      return [
        for (final row in data) CivicWard.fromJson(row as Map<String, dynamic>),
      ];
    });

final civicOfficialSearchProvider = FutureProvider.autoDispose
    .family<List<CivicOfficial>, OfficialSearch>((ref, search) async {
      final data = await ref
          .watch(apiClientProvider)
          .getJson(
            '/search/officials',
            query: {
              if (search.query.isNotEmpty) 'q': search.query,
              if (search.ward != null) 'ward': search.ward,
              if (search.category != null) 'category': search.category,
              'offset': search.page * civicPageSize,
              'limit': civicPageSize,
            },
          );
      return _officials(data);
    });

final civicIssueOfficialsProvider = FutureProvider.autoDispose
    .family<List<CivicOfficial>, int>((ref, issueId) async {
      final data = await ref
          .watch(apiClientProvider)
          .getJson('/issues/$issueId/officials');
      return _officials(data);
    });

List<CivicOfficial> _officials(dynamic data) => [
  for (final row in data as List<dynamic>)
    CivicOfficial.fromJson(row as Map<String, dynamic>),
];
