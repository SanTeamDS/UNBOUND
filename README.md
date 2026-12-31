# UNBOUND

UNBOUND is Team DS's Godot 4.8 vehicle sandbox and city prototype.

## Included systems

- Forward+ desktop rendering and Mobile Android rendering.
- Jolt Physics vehicle simulation with steering, grip, assists, drift and water interaction.
- Day/night lighting, road lamps, rain, wet-road response, water and atmosphere effects.
- Riverside city slice, vehicle lab, settings, pause/menu shell and touch controls.
- Regression tests under `godot/tests`.

## Project layout

- `godot/project.godot` - Godot project entry point.
- `godot/game/World.tscn` - main city scene.
- `godot/lab/DrivingLab.tscn` - vehicle laboratory.
- `godot/vehicles` - vehicle controllers and views.
- `godot/game/world/slice_district` - Riverside district, roads, water and materials.
- `godot/tests` - integration, graphics, UI and physics checks.

## Local run

Open `godot/project.godot` in Godot 4.8 stable. Use Forward+ on desktop and Mobile on Android. The project requires the Jolt Physics module available in the selected Godot build.

## CI builds

GitHub Actions workflow: `.github/workflows/build.yml`.

- Push a tag matching `v*` or run the workflow manually.
- The workflow exports `UNBOUND.exe` and `UNBOUND-debug.apk`.
- Both files are uploaded as workflow artifacts. Tagged builds also receive a GitHub Release.

## Android

The Android export uses package id `org.teamds.unbound` and arm64/x86_64 targets. For a signed production package, configure the Android keystore locally or in GitHub Actions secrets; the repository does not contain signing keys.

## Tomsk map: T3 water and coast

Select **Томск** in the map menu for the 1:1 offline city terrain, artificial external coast and mapped OSM river/lake surfaces. [T3 implementation, verified views and water limitations](docs/Tomsk-T3.md). [T3 structural quality, physics and performance checks](docs/Tomsk-T3-Quality.md). [Archived T1/T2 quality revision](docs/Tomsk-Revision.md). Elevations use adapted Copernicus GLO-30 data; city outline © OpenStreetMap contributors (ODbL). [Data attribution and licence notices](godot/game/world/tomsk/NOTICE.txt).

## Credits and licenses

Third-party assets and attribution requirements are documented in `godot/game/player/provenance/credits.txt`, `CHARACTER_CREDITS.md` and the asset-specific files. Keep those notices with every redistribution.
