import json
from pathlib import Path
import numpy as np
from scipy.spatial.transform import Rotation
src = Path(__file__).resolve().parent/'source'
rig = json.loads((src/'default.mhskel').read_text())
weights = json.loads((src/'default_weights.mhw').read_text())['weights']
obj = (src/'base.obj').read_text().splitlines()
v = np.array([s.split()[1:4] for s in obj if s.startswith('v ')],float)
for name,k in [('caucasian-male-young',1),('universal-male-young-maxmuscle-averageweight',.48)]:
    delta = np.loadtxt(src/(name+'.target'))
    v[delta[:,0].astype(int)] += delta[:,1:]*k
# Additive targets in source coordinates, before deriving joint centres.
sculpt = {
    'head-age-incr': .18, 'head-square': .18,
    'head-scale-depth-decr': .12, 'head-scale-vert-decr': .10, 'head-oval': .18, 'chin-width-incr': .36,
    'chin-cleft-incr': .18, 'chin-prominent-incr': .24,
    'nose-scale-depth-incr': .07, 'nose-trans-forward': .035, 'nose-trans-backward': .10, 'nose-scale-depth-decr': .12, 'nose-width2-decr': .18,
    'nose-point-width-decr': .14, 'nose-point-width-incr': .06, 'nose-nostrils-width-decr': .12,
    'mouth-upperlip-volume-incr': .15, 'mouth-lowerlip-volume-incr': .11,
    'mouth-scale-horiz-decr': .08, 'mouth-trans-down': .06, 'mouth-cupidsbow-width-incr': .14,
    'forehead-scale-vert-decr': .20, 'forehead-trans-backward': .10, 'chin-height-incr': .10,
    'eyebrows-trans-forward': .28, 'eyebrows-trans-down': .23,
    'l-cheek-bones-incr': .31, 'r-cheek-bones-incr': .31,
    'torso-vshape-incr': .28, 'torso-muscle-pectoral-incr': .12,
    'torso-muscle-dorsi-incr': .25,
}
for name, strength in sculpt.items():
    delta = np.loadtxt(src/(name+'.target'))
    v[delta[:,0].astype(int)] += delta[:,1:]*strength
tex = np.array([s.split()[1:3] for s in obj if s.startswith('vt ')],float)
tex[:,1] = 1-tex[:,1]
faces,uvs = [],[]
for line in obj:
    if line.startswith('g helper'): break
    if line.startswith('f '):
        q = [int(i.split('/')[0])-1 for i in line.split()[1:]]
        uv = [int(i.split("/")[1])-1 for i in line.split()[1:]]
        for k in range(2,len(q)):
            uvs.append([uv[0],uv[k-1],uv[k]])
            faces.append([q[0],q[k-1],q[k]])
faces = np.array(faces)
size = faces.max()+1
v[:,1] -= v[:size,1].min()
v *= 1.82/v[:size,1].max()
def joint(name,at='head'):
    return v[rig['joints'][rig['bones'][name][at]]].mean(0)

anchors = json.loads((src.parents[1]/'original-human-R4/driver-joint-anchors.json').read_text())
names = sorted(anchors)
rest = {k:np.array(b['p']) for k,b in anchors.items()}
shift = np.array([0,0,-.033])
rest['Jaw'] = joint('jaw')+shift
transforms = {}
mapping = {}
def orient(a,b):
    # Match both endpoints in the bind pose. Preserve transverse radii.
    unit = a/np.linalg.norm(a)
    rotation = Rotation.align_vectors([b/np.linalg.norm(b)],[unit])[0].as_matrix()
    stretch = np.linalg.norm(b)/np.linalg.norm(a)
    result = rotation @ (np.eye(3)+(stretch-1)*np.outer(unit,unit))
    assert np.linalg.norm(result @ a-b)<1.e-8
    return result

for side,tag,s in [('Left','.L',1),('Right','.R',-1)]:
    shoulder,elbow,wrist,hip,knee,ankle = [joint(n+tag) for n in
        ('upperarm01','lowerarm01','wrist','upperleg01','lowerleg01','foot')]
    a = shoulder+shift
    b = np.array([s*.464,1.435,-.016])
    c = np.array([s*.704,1.421,-.009])
    hand = joint('finger3-1'+tag)-wrist
    across = joint('finger2-1'+tag)-joint('finger5-1'+tag)
    rot = Rotation.align_vectors([[s,0,0],[0,0,1]],[hand/np.linalg.norm(hand),across/np.linalg.norm(across)])[0].as_matrix()
    for part,source,dest,r in [
        ('UpperArm',shoulder,a,orient(elbow-shoulder,b-a)),
        ('LowerArm',elbow,b,orient(wrist-elbow,c-b)),
        ('Hand',wrist,c,rot),
        ('UpperLeg',hip,[s*.101,.972,0],orient(knee-hip,np.array([s*.017,-.444,.028]))),
        ('LowerLeg',knee,[s*.118,.528,.028],orient(ankle-knee,np.array([0,-.453,-.04]))),
        ('Foot',ankle,[s*.118,.075,-.012],np.eye(3))]:
        rest[side+part] = np.array(dest)
        transforms[side+part] = source,np.array(dest),r
    for parent,child in [('UpperArm','LowerArm'),('LowerArm','Hand'),('UpperLeg','LowerLeg'),('LowerLeg','Foot')]:
        p,q,r = transforms[side+parent]
        end,anchor,_ = transforms[side+child]
        assert np.linalg.norm(q+r@(end-p)-anchor)<1.e-6, (side,parent)
    rest[side+'Toes'] = joint('toe2-1'+tag)-ankle+rest[side+'Foot']
    transforms[side+'Toes'] = transforms[side+'Foot']
    for i,finger in enumerate(['Thumb','Index','Middle','Ring','Little'],1):
        segments = ['Metacarpal','Proximal','Distal'] if i==1 else ['Proximal','Intermediate','Distal']
        for k,segment in enumerate(segments,1):
            key = f'finger{i}-{k}'+tag
            name = side+finger+segment
            mapping[key] = name
            rest[name] = c+rot@(joint(key)-wrist)
            transforms[name] = transforms[side+'Hand']
    for key in weights:
        if not key.endswith(tag): continue
        for prefix,part in [('upperarm','UpperArm'),('lowerarm','LowerArm'),('clavicle','Shoulder'),
                            ('shoulder','Shoulder'),('wrist','Hand'),('metacarpal','Hand'),
                            ('upperleg','UpperLeg'),('lowerleg','LowerLeg'),('foot','Foot'),('toe','Toes')]:
            if key.startswith(prefix): mapping[key] = side+part
mapping.update(jaw='Jaw',root='Hips',spine01='Chest',spine02='Chest',spine03='Spine',spine04='Spine',spine05='Hips')
skin = np.zeros((size,len(names)))
for key,pairs in weights.items():
    name = mapping.get(key,'Hips' if key.startswith('pelvis') else 'Chest' if key.startswith('breast')
                       else 'Neck' if key.startswith('neck') else 'Head')
    for i,w in pairs:
        if i<size: skin[i,names.index(name)] += w
assert skin.sum(1).min()>.95
skin /= skin.sum(1,keepdims=True)
body = np.zeros((size,3))
for i,name in enumerate(names):
    p,q,r = transforms.get(name,(np.zeros(3),shift,np.eye(3)))
    body += ((v[:size]-p)@r.T+q)*skin[:,i,None]

from form import refine
refine(body)
from form import round_cranium
for _ in range(2):
    body,faces,skin,tex,uvs = round_cranium(body,faces,skin,tex,uvs)
size = len(body)
assert np.allclose(skin.sum(axis=1),1)
from form import relax_crown
for _ in range(3):
    relax_crown(body,faces)
