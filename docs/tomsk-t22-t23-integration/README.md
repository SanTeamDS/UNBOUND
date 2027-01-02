# UNBOUND — spatial framework T22–T23

Both data layers are in the primary `godot/` project. No texture, mesh, building, collision, physics, traffic, weather, lighting or audio change. T22 query can be enabled with `-- --tomsk-t22-zones` (additive to normal T21 defaults); pure T22 query and T23 RefCounted query are available for future tooling. T23 does not automatically route or weld uncertain links. Normal game launch is unchanged visually.

- T22: 176.800857 km² current runtime city, 39 categories, 48,202 source rows, 55,950 fragments, 838/1,720 tiles. 24.752010 km² explicitly unknown. Mapped, inferred and source-only records remain distinguished. 33,985 independent points no misses or overlap; small numerical GIS gaps 0.227m² and overlap 1.597m² documented separately. Actual World 39 fixtures plus outside/cache passed, including main.
- T23: 52,624 graph records, 765.148 km source-supported paths/crossings/sidewalks, 1,386.832 km separately conditional shared roads; 7,589 anchor/feature records, 46 documented repair proposals. 54,407/54,407 runtime checks in common staging, including 60 physics samples; no actual new passages or colliders.
- Shared coordinate verification: 365/365 checks, all 60 sample positions inside T22 and the 500m sector agrees; 38 pedestrian surface, 13 road, 9 rough transport surface. Both same tests in main.
- Packages, raw reports, source catalogs, and coverage maps: `docs/tomsk-t22-world-framework/`, `docs/tomsk-t23-walk-framework/`. Data files require ~69 MB on disk, lazy queries avoid loadingthe whole city into memory.
- Three previous main source files backed up, 13 new files, latest unrelated main audio/settings preserved. See `main-promotion-manifest.json` and `FINAL-QA.json`. No public release or Android testing.
