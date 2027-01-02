# UNBOUND: T9–T16 promoted to main

The main `godot/` project now enables the verified Tomsk city stages and audio layer by default. Windows desktop UNBOUND.lnk is unchanged and points to this project. The previously tested isolated copy remains available. Newer main-project controls, vehicle/player mechanics, menus, statistics, gamepad feedback and all unrelated main-only files were retained. No people/traffic stage T13 was promoted. Optional lane proposals remain disabled.

Backup: `pre-promotion/` contains the 9 replaced/merged main files, SHA-256 verified; `manifest.json` lists added and updated files and final hashes. To retain historical defaults in an investigative run use `-- --unbound-legacy` (or `--unbound-legacy-audio` for only the new sound layer). The original separate stage launcher remains available.

Main QA without T-stage flags: 1015/1015 citywide Jolt checks; 13/13 GPU scenes; 34/34 audio checks; 8/8 imported mask images byte-identical after RGBA8 conversion; original settings menu, ControlProfile validation and world pause tests passed. Actual shortcut executable/arguments verified with automatic test shutdown, exit 0. No shader/script errors in visual, ordinary launch or audio live logs. Imported masks removed the former runtime raw-PNG warning.

No Android export / install / release or GitHub publication was performed. Raw geography pack paths and license files are in the export filter; exported application still needs dedicated release QA. Old WeatherTest dry-braking failure remains independent of this promotion.
