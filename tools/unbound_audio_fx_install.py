"""Install the opt-in UNBOUND Foley layer into an explicitly selected staged Godot project.
No map, physics or licensed resource is replaced. Refuses an unknown settings file shape."""
from pathlib import Path
import argparse, shutil, tempfile
ap=argparse.ArgumentParser();ap.add_argument('--project',required=True,type=Path);args=ap.parse_args()
p=args.project.resolve();src=Path(__file__).parent/'unbound_audio_fx'
if not (p/'project.godot').is_file():raise SystemExit('Not a Godot project')
def guarded(s,old,new):
    if s.count(old)!=1:raise SystemExit('Settings integration conflict: '+old[:90])
    return s.replace(old,new)
settings=p/'lab/Settings.gd';project=p/'project.godot'
s=settings.read_text('utf8');g=project.read_text('utf8')
if 'UNBOUND City Audio FX' not in s:
    s=guarded(s,'const GROUPS := {','static var GROUPS := _fx_groups({')
    s=guarded(s,'}\nstatic var CATEGORIES := _category_keys()', '''})
# UNBOUND City Audio FX: rows, defaults and feedback only when the stage is enabled.
static func _fx_groups(groups:Dictionary)->Dictionary:
	if OS.get_cmdline_user_args().has("--unbound-audio-fx"):
		groups["Звук"]["Мир и интерфейс"]=["ambience_volume","foley_volume","ui_volume","field_fx"]
	return groups

static func _fx_defaults()->Dictionary:
	var values:=DEFAULTS.duplicate()
	if OS.get_cmdline_user_args().has("--unbound-audio-fx"):
		values.merge({"ambience_volume":7,"foley_volume":8,"ui_volume":6,"field_fx":1})
	return values

static var CATEGORIES := _category_keys()''')
    s=guarded(s,'const ROWS := {','''const ROWS := {
	"ambience_volume":["Окружение и дождь",LEVELS],
	"foley_volume":["Шаги и приземления",LEVELS],
	"ui_volume":["Интерфейс",LEVELS],
	"field_fx":["Пыль и брызги под ногами",OFF_ON],''')
    s=guarded(s,'var state := DEFAULTS.duplicate()','var state := _fx_defaults()')
    s=guarded(s,'\n\tstate = DEFAULTS.duplicate()','\n\tstate = _fx_defaults()')
    s=guarded(s,'if key.ends_with("_volume") or key == "motion":','if key.ends_with("_volume") or key in ["motion","field_fx"]:')
    s=guarded(s,'func _apply_feedback() -> void:', '''func _apply_feedback() -> void:
	var field_mix:=get_node_or_null("/root/CityAudioFX")
	if field_mix!=null and state.has("ambience_volume"):field_mix.apply_mix(state)''')
entry='CityAudioFX="*res://game/audio_fx/CityAudioFX.gd"'
if entry not in g:g=guarded(g,'[autoload]','[autoload]\n'+entry)
vehicle=p/'vehicles/unbound/audio/VehicleAudio.gd';v=vehicle.read_text('utf8')
if 'UF World' not in v:
    v=guarded(v,'AudioServer.set_bus_send(index, &"Master")','AudioServer.set_bus_send(index, &"UF World" if OS.get_cmdline_user_args().has("--unbound-audio-fx") and AudioServer.get_bus_index(&"UF World")>0 else &"Master")')
# All guards run before writing. Copy bank + scope-owned additions; never remove other files.
d=p/'game/audio_fx';d.mkdir(parents=True,exist_ok=True)
for f in ('CityAudioFX.gd','FieldFX.gd','AudioAtlas.gd','AudioAtlas.tres'):
    shutil.copyfile(src/f,d/f)
shutil.copytree(src/'bank',d/'bank',dirs_exist_ok=True)
for qa in ('Smoke.gd','FrameBench.gd'):
    if (src/qa).is_file():
        (p/'tests/audio_fx').mkdir(exist_ok=True,parents=True);shutil.copyfile(src/qa,p/'tests/audio_fx'/qa)
for fn,value in [(settings,s),(project,g),(vehicle,v)]:
    if fn.read_text('utf8')!=value:
        ending='\r\n' if b'\r\n' in fn.read_bytes() else '\n'
        with tempfile.NamedTemporaryFile(dir=fn.parent,delete=False) as t:t.write(value.replace('\n',ending).encode('utf8'))
        Path(t.name).replace(fn)
print('Installed',d,'; launch with -- --unbound-audio-fx; without flag old settings and playback remain.')
