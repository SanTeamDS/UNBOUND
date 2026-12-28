extends RefCounted
## Analytic whole-root height retarget for a grounded traverse. The accepted
## authoring-height moves are not altered. No offsets in bone space, no bigger
## jump, no extra reach and no permission to stand on a blocked destination.
const VAULT_BASE:=1.10
const MANTLE_BASE:=1.0

static func standing_kind(rise:float,depth:float,limit:float,vault:bool,mantle:bool,climb:bool)->String:
	if not is_finite(rise) or not is_finite(depth) or depth<=0. or rise>limit:return ""
	# Preserve the existing priority in the overlap at the authored yard.
	if rise>=1.00 and rise<=1.22 and depth<.95 and vault:return "vault"
	if rise>=.84 and rise<=1.16 and depth>=.7 and mantle:return "mantle"
	if rise>=1.80 and depth>=.82 and climb:return "climb"
	# Only add previously unreachable sizes; sweep, exit and footplate checks
	# still apply to every newly eligible path in the controller.
	if rise>=.58 and rise<1.0 and depth<.95 and vault:return "vault"
	if rise>=.70 and rise<=1.48 and depth>=.70 and mantle:return "mantle"
	if rise>1.48 and depth>=.82 and climb:return "climb"
	return ""

static func adapted_ground(kind:String,rise:float)->bool:
	return (kind=="vault" and absf(rise-VAULT_BASE)>.15) or (kind=="mantle" and absf(rise-MANTLE_BASE)>.15)

static func root_y(kind:String,rise:float,phase:float,entry:float)->float:
	if not adapted_ground(kind,rise):return 0.
	var correction:float=(VAULT_BASE if kind=="vault" else MANTLE_BASE)-rise
	# The authored origin lies below/above the launch plane by 'correction'.
	# Feet remain on that plane at entry. Rebase to the actual lip before
	# hand/hip support. A vault lands back on the ground, unlike a mantle.
	var p:=clampf(phase,0.,1.)
	var enter:=1.-smoothstep(maxf(.12,entry),maxf(.32,entry+.18),p)
	var exit:=smoothstep(.65,.94,p) if kind=="vault" else 0.
	return correction*(enter+exit)

