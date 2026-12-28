# Mumbai ward data, responsibility tags, and official search

Status: In progress

## Owner decisions

- Use both the 227 electoral wards and the 26 administrative wards in the
  supplied directory. Let residents search for officials by name, ward, issue
  category, or department from the Search tab.
- Store in-app responsibility tags for new reports. A schema change is approved
  for this feature. The PostgreSQL move remains separate.
- Use GPT-6.3 Astra High for architecture and schema decisions, with the current
  agent implementing the reviewed design.

## Ward and office source checks

- `seed/Mumbai_ward_data/mumbai_civic_scraped.json` has 227 unique electoral
  IDs, 26 unique administrative codes, 31 departmental entries, and eight
  helpline records. It contains no boundary rings or coordinates. Its pincode
  lists are derived from older polygons and are approximate. Its K/N and P/E
  administrative records have no separate electoral crosswalk.
- BMC's [final electoral delimitation map](https://portal.mcgm.gov.in/irj/go/km/docs/documents/MCGM%20Department%20List/Assessment%20And%20Collection%20%28Election%29/Docs/Election%20Department/BMC%20General%20Election%202025/Ward%20Formation/Final/Final%20Prabhag%20Maps%202025/BMC%20All%20Final%20Prabhag%20in%20One%20Map_2025.pdf)
  covers all 227 wards and records approval on October 3, 2025. Compare
  council membership against [the state election results](https://mahasec.maharashtra.gov.in/Site/Upload/PDF/Municipal%20Corporations%20final%20party%20wise%20position.pdf)
  and the underlying ward-level records when verifying names. The published
  party totals alone cannot verify each name.
- The current electoral [GeoJSON candidate](https://gist.github.com/shijithpk/5b3e01d9f576f5b3008737a4a817d008)
  has no stated reuse license. The [comparison project catalog](https://github.com/in-rolls/mumbai-ward-shp/blob/main/data/catalog.json)
  also records no explicit reuse license for its PDF-derived layer or the
  other inspected trace. It documents overlaps in the community layer and
  invalid polygons in the alternative trace. Treat the official PDF as the
  reference when validating an authorized machine-readable layer.
- BMC confirms [26 administrative ward offices and the two splits](https://www.mcgm.gov.in/irj/go/km/docs/documents/Tenders/ETH/ETH_8000070996_140824.pdf#page=17).
  Its [public ward map](https://portal.mcgm.gov.in/irj/portal/anonymous/BMC-on-Map-Wards-Offices?guest_user=english)
  describes 24 administrative wards. Current geometry for the split areas is
  still required for automatic tagging there.
- Use the [2026 BMC Civic Diary](https://portal.mcgm.gov.in/irj/go/km/docs/documents/HomePage%20Data/BMC_English%20Civic%20Diary_2026.pdf)
  to verify official titles and business contact details. Tag responsibility
  from geography and service remit. The district ward office, elected
  councillor, and department can have distinct roles in the same report.

## Initial routing evidence

| Issue category | Operational responsibility to verify |
| --- | --- |
| Pothole or municipal road damage | Ward roads or maintenance engineer and ward Assistant Commissioner; verify the asset owner for roads maintained by another agency. [BMC ward FAQ](https://portal.mcgm.gov.in/irj/go/km/docs/documents/HomePage%20Data/FAQ/SANKALAN%20FAQ%20-ENGLISH%20COPY-%20MCGM%20MUMBAI.pdf#page=307) |
| Sewer overflow | Ward maintenance first contact and Sewerage Operations for municipal sewer assets. [Ward FAQ](https://portal.mcgm.gov.in/irj/go/km/docs/documents/HomePage%20Data/FAQ/SANKALAN%20FAQ%20-ENGLISH%20COPY-%20MCGM%20MUMBAI.pdf#page=307) · [Sewerage Operations](https://www.mcgm.gov.in/irj/portal/anonymous/qlchfengsewops1?guest_user=english) |
| Rainwater flooding, blocked storm drain | Storm Water Drains for municipal drains. A generic flooding or safety report may need classification before naming a department. [Storm Water Drains responsibilities](https://portal.mcgm.gov.in/irj/go/km/docs/documents/MCGM%20Department%20List/Chief%20Engineer%20%28Storm%20Water%20Drains%29/RTI%20Manuals/Ch%20Engineer_SWD_RTI_E03.pdf) |
| Water supply, leak on the distribution network, or contamination | Hydraulic Engineer department and the relevant water-works office. [Hydraulic Engineer services](https://portal.mcgm.gov.in/irj/portal/anonymous/qlhydrlc) |
| Garbage or street cleaning | Ward Solid Waste Management for service delivery. Separate routine collection from escalation to a senior role. [BMC Solid Waste Management responsibilities](https://portal.mcgm.gov.in/irj/go/km/docs/documents/Tenders/ETH/ETH_8000062369_070324.pdf#page=118) |
| Roadside tree hazard or municipal garden | Ward Gardens or Tree Authority. [Garden and Tree Authority](https://portal.mcgm.gov.in/irj/portal/anonymous/qlgardenauth?guest_user=english) |
| Road or footpath encroachment | Ward Assistant Engineer (Maintenance) for the category described in the BMC FAQ. Property and building cases need their own routing. [BMC ward FAQ](https://portal.mcgm.gov.in/irj/go/km/docs/documents/HomePage%20Data/FAQ/SANKALAN%20FAQ%20-ENGLISH%20COPY-%20MCGM%20MUMBAI.pdf#page=307) |
| Household power or street lighting | Household outages go to the supplying utility. Street lighting requires an asset-owner match. Ward location alone is insufficient to name a utility. [MERC distribution licences](https://new.merc.gov.in/licences-issued-type/distribution-licences/) · [BMC Year Book on BEST](https://www.mcgm.gov.in/irj/go/km/docs/documents/HomePage%20Data/Whats%20New/English%20Year%20Book%202025%20Portal.pdf#page=224) |

The [BMC MARG portal](https://marg.mcgm.gov.in/MARG/welcomePage.html) is the
official complaint channel. LocalLens responsibility tags communicate which
office may handle the issue. Tagging does not submit a complaint or confirm
delivery to an office.

## Reviewed design and files to touch

- `backend/app/features/civic/` and one Alembic revision — add versioned civic
  wards, directory offices, and historical issue tag snapshots. Import a
  public-field projection of the supplied records. Support independent
  administrative and electoral GeoJSON layers with source and reuse metadata.
- `backend/seed.py`, `backend/alembic/env.py`, the issue creation service and
  router, and the search router — register the new tables, keep the directory
  seeded, persist tags in the issue transaction, and expose visibility-checked
  tags and paginated directory search. Do not create login accounts from the
  directory or grant answering privileges through tags.
- Flutter Search, Wards, issue detail, and localization files — show both ward
  types, offer an Officials search mode, and render the three kinds of tags.
- Backend geo endpoints and Flutter map — select an authoritative ward layer
  and present an unavailable state until the approved polygons are installed.
- Targeted backend and Flutter tests for directory import, polygon matching,
  public and restricted issues, and the search interface.

Exact routing uses independently matched polygons and skips uncertain
boundaries. Location protection is applied before routing. Keep map layers
separate from the directory so all 253 ward entries can be searched even
when an authorized current shape is unavailable.

## Verify command

Use disposable SQLite databases to verify import, migration, issue tagging,
and filtered official search. Exercise public and restricted reports, plain
text aliases, both ward types, unknown and overlapping boundaries, and missing
service ownership. Validate the Search tab and issue detail on Flutter.

Run the applicable backend tests from `backend/` with an isolated database.

```bash
LOCALLENS_DATABASE_URL=sqlite+aiosqlite:///:memory: .venv/bin/pytest -q \
  tests/features/civic tests/features/geo tests/features/search \
  tests/features/issues tests/test_seed_target.py
```

From `app/`, run `flutter analyze --no-pub` and
`flutter test --no-pub test/features/search test/features/ward test/features/issue_detail test/features/map`.

## Boundary import

After upgrading the schema, run the importer once per authorized WGS84 layer
from `backend/`. Use the real ward-code property, source URL, publication date,
and reuse authorization for each layer. Use `--kind admin` for the 26
administrative wards and `--kind electoral` for the 227 electoral wards.

```bash
.venv/bin/python -m app.features.civic.import_geometry /path/to/wards.geojson \
  --database-url "$LOCALLENS_DATABASE_URL" --kind electoral --code-property code \
  --version 2025-10-03 --source-url "$WARD_SOURCE_URL" --license "$WARD_REUSE_REFERENCE"
```
