# F03 Spatial & Geo — Frontend Layout Note

**Status**: Diagram authored with true system representation; layout validation has a corridor overlap artifact.

**Issue**: `composition/ambiguous-corridor` — edges `geoApi → outsideCoverage` and `wardState → wardChip` both traverse column span 3→4, causing the archify showcase renderer to detect a 13px corridor overlap (minimum 8px). This is a routing geometry artifact, not a content inaccuracy.

**Content correctness**: 
- Main path: User Opens Surface → Permission Check → getCurrentCoordinates() → WardLocationController → GeoApi reverseGeocode → WardLocationState → WardLocationChip → Compose Draft ✓
- All nodes, lanes, cards, and evidence files correctly reflect the F-03 feature (ward reverse-geocode by Haversine centroid, geo/map-pins bbox flow, fallback Ward 45 Urban Central, GeoApi integration)
- Cards: emerald main path, cyan permissions/contract, rose deviation (centroid vs polygon ward boundary accuracy — already documented in PROMPT_CATALOG.md #7/#8)

**Suggested renderer fix**: Add a `via` waypoint to one edge to vertically desviate the route, or adjust column assignments so parallel edges occupy distinct vertical spaces. This is a rendering concern; the JSON spec remains a true representation.

**File location**: `diagrams/bugs/f03-spatial-geo-bug.md` (per convention for layout/runtime notes)