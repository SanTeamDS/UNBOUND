extends RefCounted

# Indices 0–4 are stored in older controls.cfg files. Append only.
const MODELS := ["Авто","Xbox","PlayStation","Nintendo","Generic","Elite","Edge","Switch2","Other2","Other4"]
const TITLES := ["Авто","Xbox","DualSense","Switch Pro","Другой","Xbox Elite","DualSense Edge","Switch 2 Pro","Другой · 2 сзади","Другой · 4 сзади"]
const ORDER := [0,4,1,5,2,6,3,7,8,9]

static func detect(device_name:String) -> String:
    var model := device_name.to_lower()
    if "dualsense edge" in model or "ps5 edge" in model: return "Edge"
    if "xbox" in model or "xinput" in model:
        return "Elite" if "elite" in model else "Xbox"
    if "dualshock" in model or "dualsense" in model or "playstation" in model or "ps4" in model or "ps5" in model: return "PlayStation"
    if "switch 2 pro" in model: return "Switch2"
    if "switch" in model or "nintendo" in model or "joy-con" in model: return "Nintendo"
    return "Generic"

static func rear_count(model:String) -> int:
    match model:
        "Elite","Other4": return 4
        "Edge","Switch2","Other2": return 2
    return 0

static func rear_button(model:String, code:int) -> bool:
    return code >= JOY_BUTTON_PADDLE1 and code < JOY_BUTTON_PADDLE1 + rear_count(model)

static func extra_name(model:String, code:int) -> String:
    var index := code - JOY_BUTTON_PADDLE1
    if index < 0 or index >= 4: return ""
    # SDL order is upper right, upper left, lower right, lower left.
    match model:
        "Elite": return ["P1","P3","P2","P4"][index]
        "Edge": return ["RB","LB","Fn R","Fn L"][index]
        "Switch2": return ["GR","GL","",""][index]
    return "M%d" % (index + 1) if rear_button(model,code) else ""
