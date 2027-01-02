# T9 urban props — verified original models

Upstream: **BeamNG.Earth**, TecnaGamer, commit `8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b`. Original procedural models from the verified folders below, not from the proprietary BeamNG.drive levels. MIT license retained verbatim in `LICENSE-BeamNG-Earth-MIT.txt`.

- Source: `mod/beamng_earth/levels/beamng_earth/art/shapes/beamngEarth/{city_lamps,fr_fences,fr_furniture,regional_poles}/*.dae`.
- Original source geometry is generated in `tools/build_city_lamps.py`, `build_french_fences.py`, `build_french_furniture.py`, `build_regional_poles.py`; the shared writer is `build_rail_crossing_props.py`. [Regional-furniture credits](https://github.com/TecnaGamer/BeamNG.Earth/blob/8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b/CREDITS.md), [French furniture provenance](https://github.com/TecnaGamer/BeamNG.Earth/blob/8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b/docs/FRENCH_FURNITURE_EXPERIMENT.md).
- For Godot, the COLLADA source is transformed by the proper rotation `(x,y,z)->(x,z,-y)` to metres and Y-up. The GLBs contain only one visual mesh, with separate surface materials (PBR constants from upstream, colors clamped to valid glTF range). No texture or material-map files were copied from the mod or game; in particular, none of the referenced external masonry, wood or concrete textures are required. No BeamNG collision objects or collision geometry copied. Near and far visual source LODs are separate files (`name.glb`, `name_lod1.glb`).
- Trees and most bench stock shapes in BeamNG.Earth reference official BeamNG.drive models, not transferred. For the bench, an original UNBOUND design is supplied instead, adapted from the existing project-owned T7 implementation (`tools/tomsk_t7_urban_details.gd`): slatted wood, steel frame, four legs and support bars. There is no third-party bench or tree geometry in this pack.

## Stable names and axes

All assets in `glb/`. Coordinates in Godot local space. The pivot stays at the source ground center. Fence panels intentionally embed ~0.06 m below terrain and are centered along +X. Nominal repeat pitch of upstream panels is 2.2 m; cap overhang gives 2.264 m actual width on some models. Scale X to exactly fill the relevant fence segment. All are visual-only; no collision bodies included, and no positions in this pack.

| GLB | Width X x Height Y x Depth Z (m) | Forward / pivot |
|---|---|---|
| `bne_lamp_eu_steel.glb` | 2.93 × 8.96 × .38 | +X arm toward road; Y=0 ground |
| `bne_lamp_eu_concrete.glb` | 2.91 × 8.96 × .32 | +X arm toward road; Y=0 ground |
| `bne_fr_lantern.glb` | .58 × 5.4 × .58 | symmetric pedestrian lamp; Y=0 ground |
| `bne_fr_fence_iron.glb` | 2.264 × 1.29 × .32 | +X along panel, center pivot |
| `bne_fr_fence_mesh.glb` | 2.264 × 1.20 × .32 | same |
| `bne_fr_fence_wood.glb` | 2.264 × 1.22 × .32 | same |
| `unbound_park_bench.glb` | 1.72 × .945 × .623 | +X long side, -Z front toward path; Y=0 ground |

Additional upstream fence variants: brick, dark_stone, limestone, rails, slats. Poles and source regional road markers are also retained as assets only; markers are **not** to be freely placed as traffic signs without appropriate OSM data or separately verified national rules.

## QA and reproducibility

`asset-provenance.json` records exact source paths and SHA-256, generator, original authoring tool, resulting GLB hashes, per-LOD vertex bounds, dimensions and triangle count. `convert_original_models.py` converts from the selected snapshot in `build/tomsk_t9_beamng_assets_raw` without Blender or proprietary game files. `validate_assets.gd` is a standalone Godot 4.8 headless test (dynamic GLTFDocument, no import cache required). `godot-import-qa.json`: **41 GLBs, 0 failures**, all single visual meshes with materials and matching triangle counts; bounding-box error below 0.00001 m; zero collision nodes. This verifies import and geometry, not an actual runtime placement, lighting calibration or mobile FPS. Assets have not been integrated into the main project or published independently.
