# Unbound 0.1.4 ground locomotion source provenance
Original ready motion capture: Open Motion Project by ACCAD / The Ohio State
University, CC BY 3.0 Unported (commercial redistribution/adaptation permitted
with attribution): https://accad.ohio-state.edu/research/motion-lab/mocap-system-and-data
https://creativecommons.org/licenses/by/3.0/
Public source archives accessed directly from the official university page:
https://accad.ohio-state.edu/sites/accad.osu.edu/files/Male1_bvh.zip
https://accad.ohio-state.edu/sites/accad.osu.edu/files/Male2_bvh.zip

Selection was made by actual raw comparative playback, not asset names.
Seven raw samples compared side/front at native timing: ACCAD Male1 and
Male2 run/walk; Quaternius Jog, Sprint and Walk. The Quaternius/kineMIQ GLB
ready-made sample pack (official CC0 source
https://quaternius.com/packs/universalanimationlibrary.html,
https://github.com/Kinemiq/free-game-animations,
https://huggingface.co/datasets/Kinemiq/free-game-animations) was legally
downloaded and evaluated. Its exaggerated running arms and length of step
did not match our goal so no Quaternius motion is shipped in this ground bank.
Raw preview images/video used only for evaluation, no raw BVH or GLB
source asset shipped in the game.

Selected: Male1 A1 stand steady segment; B3 slow and normal forward walk
cycles; Male2 C3 normal run; Male1 C03 high-speed lower body with Male2 C3
phase-aligned upper-arm/forearm/hand tracks. The latter combine two actual
capture clips to preserve the athletic rear heel recovery while selecting
the more natural ~90-degree elbow flex (Male1 had asymmetrical straight
arms). Male2 backwards walk/run and ready right sidesteps, mirrored for
left. Exact source crop frames, durations, stride and contact metrics:
GROUND_MOTION_BAKE_014.json.

Method: constant source-to-target anatomical axis alignment per bone,
local quaternion computed relative to actual retargeted target parent;
preserve actual captured upper/lower limb trajectory. No invented sine arm
swing or independent foot flight spline. The source's arbitrary forearm/
hand-roll coordinates are aligned to the original character's physically
correct palm +Z and fingers -Y, with a limited wrist alignment adjustment
and generic relaxed finger flex (ACCAD carries no finger tracking). One
near-torso right-forearm clearance adaptation <=25mm compensates target's
broader jacket at high sprint. Adapted to the target proportions: slight
pelvis height compensation at small steps, shorten stride at tiny analog
input, distance/cadence phase blending, actual foot contact IK and terrain
clearance. Continuous phase across analog speeds; first landing phase
matches the actual previous foot pose and advances during land, not
resetting while walking/running. All parkour/jump transitions seed pose from
actual prior rendered geometry instead of a stale uncorrected FK pose.

No proprietary GTA/TLOU data used. These are quality aspiration references
only; no claim of equivalent AAA animation budget. LaFAN1 is excluded
because its license is noncommercial/no derivatives.

Source archive/file SHA256:
1cd26aeac2ee7f20e3c0fe5082e633201bb136a714ae8f684a4f34c4421f4627  source/accad1.zip
f30dc56f8557d4b9f1bd6b8b0c4218c076471de0a9c1a20f3bc4a8b776cc14b1  source/accad2.zip
64ca5ab4a92c9da079c5e88ca509391b0a58a24ccf2a1307b16e2f0fc6b23ffc  source/kinemiq.zip
0f820d765d21e9748accbadfdd967e13b0ce71e182d03dc3129fc4d60b9271e2  source/accad1/Male1_A1_Stand.bvh
5acbd06ab7f5f0dcaa5b70c1caeba3e972e1472050ab92f9b8846ac1c8cd034e  source/accad1/Male1_B3_Walk.bvh
90bec698aea33584e4792d581946c1452d7cad0a29a4ee2656df0e04613bb95a  source/accad1/Male1_C03_Run.bvh
ef33bc8c0c3472f35cb01f494265bdf383dcff006efbe88d0762ab1572f0021c  source/accad2/Male2_C3_Run.bvh
736e9c33d4928ef3ecb246c0f379375821c7cf2cf110e590131fcd8b7f8f1987  source/accad2/Male2_B5_WalkBackwards.bvh
ad18c5b27272e9a344190f0042109f7c8e295cd4d9ac75237906a4a7fa0c35c4  source/accad2/Male2_C7_RunBackwards.bvh
bd3f28bd438e3d69dfec7d86ed5a6d6348bcaeda51d7001cdb2275fd5443e2ce  source/accad2/Male2_B23_SideStepRight.bvh
d39dc049c8310e2f8f188c067abc191109666a91041a4a0f31252a80db7fb8b5  source/accad2/Male2_C25_QuickSidestepRight.bvh

Iteration gates:
- Native1 direct retarget eliminated old sprint forward reach (.535m p95 to
  .323m p95) and exact nonadjacent limb/torso intersections (25/120 old to
  zero), but crouched stance and source roll rejected.
- Native2 target proportional lift fixes slow knee stance, native 203/203
  dense analog and 56/56 actual sole without synthetic foot paths.
- Native3 canonical wrist/forearm roll and corrected model palm chirality;
  new abstract props use equipment_motion helper; removed old conflicting
  layers. Native4 source clip selection for calmer stance/walk and real
  89.8-degree running arm flex, no excessive forward kick. One narrow
  self-collision on right forearm at sprint3/120 & ramp1/180 rejected;
  Native5 source amplitude retained, jacket clearance adjustment only
  => zero exact intersections in both sprint and ramp.
- Actual full sprint terrain routes ascend/descend 3 stair sets and ramp
  at 4.93–6.1m/s; zero shoe penetrations in all 8 grounded runs with
  terrain-aware foot support, no hidden stair slow-down. Actual jump/park
  transitions verified in integration separately.

Final Native8: narrow local jacket clearance for right forearm at acceleration,
and left forearm only when hand is physically near advancing thigh at hip
height (downhill start). A pair-only ankle separation handles actual
overlapping shoe volumes when x separation <0.158m and z/y are near;
does not clamp ordinary sprint strides/anchors. Broader candidate6 clamp
was deliberately rejected because high-speed medial knee error and true
stance coverage regressed. Native8 actual analog203/203 and sole56/56;
all 16 actual sprint and terrain jump routes no sole intrusion over25mm.
Previously suspect catch_down and ramp_down startup triangle intersections
zero on both full 67/61-frame routes; prior vault_held85 and mantle_held100
full 210-frame routes zero on Native7. Ground gait itself remains direct
actual source FK; only those narrow target-proportion accommodations.
Final independent QA across all actions performed separately against final
frozen model/controller/animation helpers.

Native16 final physical-contact revision (approved compact terrain cap):
- Actual sole support world pivot, not ankle center: roll preserves native
  shoe/toe orientation. Four local heel/metatarsal/fore/toe support points,
  world anchor switches only when previous sole portion lifts; incremental
  correction bounded by speed, directional/turn gating prevents snapping.
  The **legacy get_foot_contacts() ankle-stillness diagnostic** retains
  original meaning; during native rolling heel/toe, ankle can move even while
  contact surface is motionless. No gameplay consumer (only diagnostics).
  Historical actual_stance gate failed; do not describe it as a pass.
  Actual skin low-surface vertices separately measured: sprint Native8
  median .85/.68 m/s, zero samples <.25; Native13 (same sprint geometry and
  sole pivot as final) median .0349/.0211, p95 .078/.652, stable 23/24 and
  18/23 samples. A few strike/release outliers persist at intermediate pace
  and ramp (left p95 ~1.93/2.89), with low medians and most samples stable.
- Native16 low-walk reach uses at most 22mm pelvis compensation fading to
  zero at 1.65m/s. Previously low .49/.85m/s both soles >20mm for 53/28 of
  150 frames; final both zero; all gait_sole 56/56 pass, no false contact or
  actual floor penetration. Gait biomechanics196/196, includes direction,
  active ramps, continuous turns/stops, speed sweeps. No phase resets.
- Reset previous render state only on actual >1m teleport; no ordinary
  movement reset. Foot anchor corridor only on terrain; actual hand/thigh
  clearance only in terrain or rapid heading turn, no extra terrain rays.
- Terrain helper same 16 probes/foot, lift cap .31→.43m (debug showed old cap
  saturated on real catch staircase). Removed extra preview rays: actual
  35/35 cost checks with flat0 and all eight terrain routes ≤32 rays/tick.
  Final extended actual capture: 1286 frames over 16 sprint/jump routes,
  all zero concrete penetration above 25mm and zero exact nonadjacent skin
  triangle intersection. These are desktop/headless correctness checks, not
  actual Android GPU measurements.
