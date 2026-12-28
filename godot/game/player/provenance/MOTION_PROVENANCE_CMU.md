# TeamDS OpenWorld 0.1.2 motion sources and reproduction

## Replacement, not an animation-library reskin

0.1.2 replaces the original Quaternius locomotion and action clips in 0.1.1 with adaptively retargeted human optical motion capture from Carnegie Mellon University Graphics Lab. Fifteen clips cover relaxed idle, measured walk/jog/sprint, real backward/lateral steps, start/stop, takeoff/air/landing, low run-over, medium mantle, grab, and high climb. No existing game animation, source character, or third-party proprietary media is used. Mocap does not include reliable finger measurements: relaxed fingers and abstract toy grips are original authored procedural poses.

Primary source and license: https://mocap.cs.cmu.edu/
The official site explicitly permits including the data in commercially sold products, while prohibiting direct resale of the data even in converted form. Accordingly this project ships only compact adapted rotations embedded in the game, **not the original BVH files or a separately resold motion library**. Official acknowledgment:
"The data used in this project was obtained from mocap.cs.cmu.edu. The database was created with funding from NSF EIA-0196217."

BVH conversion source: Bruce Hahne / CMU BVH conversion, documented at https://github.com/una-dinosauria/cmu-mocap and https://sites.google.com/a/cgspeed.com/cgspeed/motion-capture/cmu-bvh-conversion. Mirror used only for individual source files because original CMU site uses ASF/AMC format. License applies to the source motion; no raw captured data shipped. Primary license directly verified 2026-12-27. 100STYLE (CC BY 4.0) evaluated but direct downloads quota-limited; **not used**.

## Source selection

Each source clip below is a real human capture from the CMU index. Frame indices refer to its original 120Hz BVH; 0th T-pose excluded. Source file paths and hashes ensure reproducibility. Only these selected clips are used:

- **idle**: CMU 127_04, frames [30, 170], 36 baked frames; native distance 0.028m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/127/127_04.bvh), SHA-256 `b33d3440caa994fcb82143b18114cd5118a0a581322fa511db6eaf47e59f7ae1`.

- **walk**: CMU 141_19, frames [617, 697], 21 baked frames; native distance 1.211m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/141/141_19.bvh), SHA-256 `1219b0ed7ef155e4c3acbd3e18525bfb926644bc1265482873fef21705aa1808`.

- **jog**: CMU 35_19, frames [27, 114], 23 baked frames; native distance 2.247m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/035/35_19.bvh), SHA-256 `5bd0b9ba5989adf696e0b3d67c3fdb8d394d1ace52eea4755d405fa344ffc8d5`.

- **sprint**: CMU 143_01, frames [7, 51], 23 baked frames; native distance 2.448m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/143/143_01.bvh), SHA-256 `df061b170ade941a60d197150438d108a4232cc7173f29e0d805db589a6af6b4`.

- **back**: CMU 141_31, frames [437, 498], 16 baked frames; native distance 1.300m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/141/141_31.bvh), SHA-256 `93976d8d998bc88d1bbdf1e65d7416e2d054029dd3ff83545f9433e12025866b`.

- **strafe**: CMU 141_33, frames [278, 352], 19 baked frames; native distance 0.830m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/141/141_33.bvh), SHA-256 `46f9cb8efecbe4ed071df093e20dcaeb9b82fa8d14cfcfaa91079cfcd921bb54`.

- **start**: CMU 143_03, frames [125, 190], 17 baked frames; native distance 0.000m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/143/143_03.bvh), SHA-256 `ee21e8d2092a2d3711bd130a78ca442872afde2e33c3301c9526141f6c8599c1`.

- **stop**: CMU 143_02, frames [65, 122], 15 baked frames; native distance 0.000m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/143/143_02.bvh), SHA-256 `c816373e42cfcc411d2eac4a70e163fe76289bfec46fe98a58e033030f612d82`.

- **takeoff**: CMU 143_06, frames [229, 250], 6 baked frames; native distance 0.000m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/143/143_06.bvh), SHA-256 `4c61ea522834ab27befa302825ec8835e2287d781b922387c1e471bee386bb13`.

- **air**: CMU 143_06, frames [250, 265], 5 baked frames; native distance 0.000m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/143/143_06.bvh), SHA-256 `4c61ea522834ab27befa302825ec8835e2287d781b922387c1e471bee386bb13`.

- **land**: CMU 143_06, frames [267, 307], 11 baked frames; native distance 0.000m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/143/143_06.bvh), SHA-256 `4c61ea522834ab27befa302825ec8835e2287d781b922387c1e471bee386bb13`.

- **vault**: CMU 127_33, frames [76, 191], 30 baked frames; native distance 0.000m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/127/127_33.bvh), SHA-256 `36e01a5567a4ad2d20800dc29856e4adc1543a8ef5bfe59d2494a1275d7d12a3`.

- **mantle**: CMU 01_02, frames [1740, 2100], 91 baked frames; native distance 0.000m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/001/01_02.bvh), SHA-256 `0086a96afe641d30af6c285e93ccf3bb9bb95630b31f91ee6a761b293219545f`.

- **grab**: CMU 01_12, frames [220, 380], 41 baked frames; native distance 0.000m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/001/01_12.bvh), SHA-256 `90f247374acd8f39b2fd41fa6da689f1180600825347e5e7c3e133434c6c07e5`.

- **climb**: CMU 01_12, frames [1730, 2050], 81 baked frames; native distance 0.000m. [Source](https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/001/01_12.bvh), SHA-256 `90f247374acd8f39b2fd41fa6da689f1180600825347e5e7c3e133434c6c07e5`.

## Adaptation strategy

- Parse BVH hierarchy and 120Hz motion, map global rest axes and source joint directions to unchanged 53-bone TeamDS skeleton. Use real movement heading so natural pelvis/torso counter-rotation remains instead of synthetic sine poses.
- Use corrected neutral hand/wrist coordinate basis and realistic unarmed curls; constrain noisy source head/foot orientation and avoid crossed ankle goals. Actual sprint contact sampled at 60Hz, other clips 30Hz. Directional steps use captured backwards/sideways motion (mirror for opposite side).
- Root displacement belongs to physics controller; the adapted motion contains local pose/height only. Match stride/cadence to actual velocity, phase-align gait cycles, blend captured starts/stops, and add modest physical-turn weight transfer.
- Real stance intention is inferred from low source ankle/toe height and world foot velocity, with true world-space ankle anchors and anatomical two-link IK. Heel/toe support probes are computed from actual skinned shoe geometry only near tiered ground; controller limits such terrain rays on flat ground.
- Parkour uses captured run-over, stepping/climb/grab/pull motions and physical-controller progress; wrist and ankle targets respect real ledge context and reach; avoid forced grip where low obstacle calls for fast hands-clear slide-like crossing. Air catch begins with safe near-side reach, then true bilateral plant.
- Compact int16 quaternions + position/contact fields, embedded zlib base64 GDScript. No full GLB/BVH or external network needed at runtime.

Reproduction: Python with NumPy+SciPy; retrieve only the listed BVHs into `source/`; run `python bake_cmu.py` alongside `bvh.py`; result is `motion_clips.gd`, `bake_report.json`. Runtime source files should be kept separate from raw source capture.

Quality comparison: `candidate_side.jpg`, `candidate_rear.jpg`, `candidate_front.jpg` are actual engine skin-deformed geometry, rendered offline CPU; they are not Android screenshots nor conceptual images. Compare motion in game also.

## 0.1.2 runtime freeze checks

Driver SHA 94184764ae53e9ea462d3e9b0a5659bb7822f452c981207978e990e55428598a; clipped adapted motion SHA 6e8a7397050c41561945cf7e7d3e2f66b3a6dc14e6f6f8cdb2420c93cbceb9a5. Compact terrain support SHA 139295d90b3667f93be58c3cf483f2a2fa69ab79ee44458d5acbcd9a459169bb. No original BVH files in source handoff. Real 0.1.2 model pose at 60Hz: vault 0/41, mantle 0/74, high climb 0/110, aircatch 0/84 frames with actual skin entering obstacle beyond 2.5cm tolerance (309 active frames, 5,894 vertices per frame). Isolated real stance 15,598/15,598 checks; six stair directions zero affected frames on pose candidate, all ascent head Y max 0.067–0.077m/frame after visual pelvis smoothing (previous ~0.27m), and descent 0.054–0.074m. Headless median78us/p95 114us on 1,800 rig updates. See QA/motion012 logs; final exact integration QA follows separately. No physical phone performance claim.
