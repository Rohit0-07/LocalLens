# Count reports against the correct ward

Status: Ready for review

## Summary

The ward metrics query matches ward labels by substring. A Ward 45 report
can count in Ward 4 and Ward 5. The ward list also runs four count queries
per ward. Match the stored name, slug or code exactly and aggregate page
totals in one query. Ward detail uses the same fields for totals, recent
reports and categories.

## Files to touch

- `backend/app/features/wards/service.py`
- `backend/tests/features/wards/test_ward_metrics_counts.py`
- This ticket, the database and pilot reviews, the two merged PostgreSQL
  tickets and the scoped feed ticket that links to them.

## Out of scope

Ward polygons, report assignment policy, new database columns and backfills.

## Verify command

From `backend`, run the ward, civic and report visibility test suites using
isolated SQLite. Run Ruff and mypy on the ward service. Refresh Graphify.

## Results

The regression reproduced Ward 45 reports appearing in Ward 4 and Ward 5
totals. The ward list now returns 20 wards in three SELECTs, down from
82. Exact name, slug and code matches count once per ward. Hidden and
unresolved Shield Mode reports remain private. Ward detail uses those
same aliases for the recent reports and category breakdown.

23 backend tests passed. Ruff and mypy passed. A disposable PostgreSQL
check confirmed the counts for Wards 4, 5 and 45. Graphify was refreshed.
