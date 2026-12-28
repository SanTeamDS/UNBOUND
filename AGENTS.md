# UNBOUND integration — working project only

Use Godot 4.8 stable, Jolt Physics, Forward+ on PC, Mobile on Android. The frozen target is SanTeamDS/UNBOUND commit 6eab9c7a803036873bdf9b45187a56a14a27a14c. Never edit sibling GitHub-Base-6eab9c7, Anchor-0.1.7, Version-0.1.8 or Vertical-Slice. Do not push without explicit user request.

- Open godot/project.godot. The gameplay entry is res://game/World.tscn; the original DrivingLab remains res://lab/DrivingLab.tscn.
- Keep the 55-bone R4 humanoid and original animation libraries, dynamic midair ledge contact, accepted gait, stairs and landings. Read game/player/provenance/ANIMATION_REQUIREMENTS.md and TRANSFER.md.
- Preserve the original RigidBody3D VehicleController, wheel physics, specifications and DrivingLab. The city owns a thin VehicleAdapter and VehicleSession, not a second driving physics implementation.
- Layer contract: static world 1, player 2, practice objects 4, loose props 8, vehicles 16, road support 32; roads/curb/ramp also have static bit 1. Player blocking mask 25; parkour probes use bit 1. Wheel support uses 32. Do not let a light cone become the wheel support.
- One active input owner, one WorldEnvironment and one sun. WorldPresentation is the shared renderer/weather settings owner; retain capability-filtered options and default adaptive resolution off. Physics remains fixed 60 Hz independent of rendering FPS.
- Keep original asset licenses and credits, QA evidence, source maps. No test signing credentials, APKs or generated .godot cache in source.
- Run a clean import and tests, then inspect actual animations and on-device performance. The source previews are CPU/offline renders unless specifically labelled real Android. Never claim phone FPS from headless results.
- New component test commands:
  godot --headless --path godot --fixed-fps 60 --script res://tests/migration/character_smoke.gd
  godot --headless --path godot --fixed-fps 60 --script res://tests/migration/WorldIntegrationTest.gd
  godot --headless --path godot --fixed-fps 60 --script res://tests/integration/DrivingLabTest.gd
  Use a separate test HOME/XDG directories when performing setting-save tests, not the user's saved settings.
- QA from the original 0.1.8 and Slice remains historical. Current gate reports in docs/qa-integration. New APK preview only with independent local test signature/package, no install or upload without user approval.

The M1 owner explicitly accepts unfinished Sport transition fit. The host opts in to SportSeatProfile.allow_unvalidated; do not silently mark this polished or enable Hatch/Offroad without their own validated marker profiles. Keep remaining contacts documented.
