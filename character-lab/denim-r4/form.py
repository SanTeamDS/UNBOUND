"""Rest-space corrections, dimensions in metres. Leave hand and foot anchors alone."""
import numpy as np

def bell(t, width):
    return np.exp(-.5*(t/width)**2)

def ramp(t,lo,hi):
    a = np.clip((t-lo)/(hi-lo),0,1)
    return a*a*(3-2*a)

def refine(body):
    x,y,z = body.copy().T
    u = abs(x)
    front = ramp(z,.02,.088)
    def region(cx,cy,w,h):
        return bell(u-cx,w)*bell(y-cy,h)
    # Clavicle, costal margin, abdominal wall and the two paraspinal columns.
    chest = region(.082,1.323,.055,.061)
    ridge = bell(y-1.446-.018*np.sin(18*u),.011)*bell(u-.09,.074)
    abdomen = region(.045,1.148,.036,.10)
    body[:,2] += front*(-.006*chest+.0045*ridge+.008*abdomen
                        -.003*region(0,1.335,.011,.09)
                        +.0024*abdomen*np.cos((y-1.15)*95))
    body[:,2] -= ramp(-z,.02,.08)*(.006*region(.041,1.2,.024,.15)
                      +.004*region(.115,1.363,.045,.055))
    # Preserve the deltoid cap and taper into the elbow, then broaden the wrist.
    arm = ramp(u,.179,.256)*ramp(u,.751,.703)
    size = arm*(.11*bell(u-.327,.062)+.105*bell(u-.54,.045)+.15*bell(u-.68,.042))
    body[:,1] += (y-(1.454-.065*(u-.2)))*size
    body[:,2] += (z+.012)*size
    # Calves and ankle transition. Restrict changes to one side of each shin.
    shin = (.052*bell(y-.34,.076)+.09*bell(y-.158,.046))*ramp(y,.085,.15)
    body[:,0] += np.sign(x)*(u-.118)*shin
    body[:,2] += (z-.01)*shin
    # Keep eyes fixed. Define the jaw angle, chin pad, midface and nasal bridge.
    lower = region(.05,1.618,.024,.025)*ramp(z,-.01,.047)
    body[:,0] += np.sign(x)*(.0035*lower-.0022*region(.077,1.703,.018,.02))
    body[:,2] += front*(.003*region(.017,1.606,.018,.015)
                       -.002*region(.04,1.651,.017,.016)
                       +.0025*region(0,1.692,.008,.015)
                       -.003*region(0,1.668,.01,.008)
                       +.0016*region(.021,1.727,.015,.008))
    body[:,1] += front*(.0024*region(.025,1.636,.009,.009)
                       -.00265*region(.009,1.726,.012,.008))
    # Settle the upper lip and lift the inner corner of the lower lid slightly.
    body[:,2] -= .0012*region(.006,1.644,.015,.006)*front
    body[:,1] -= .0007*region(.030,1.706,.012,.003)*front
    # Bring the lips into a relaxed closed position with a shallow centre dip.
    crease = 1.6397+.0008*bell(u-.017,.007)
    body[:,1] -= .00064*np.tanh((body[:,1]-crease)/.00075)*region(.011,1.637,.015,.004)*ramp(z,.1,.12)
    # Shape the alae, bridge, philtrum and the plane below the cheekbone.
    body[:,2] += front*(.0017*region(.011,1.666,.004,.004)
                      -.0012*region(.015,1.673,.003,.008)
                      -.0013*region(0,1.682,.009,.009)
                      +.0011*region(.005,1.654,.002,.006)
                      -.0016*region(.036,1.662,.012,.014)
                      +.0010*region(.039,1.692,.016,.009))
    # Narrow the opening from above, soften the lower rim.
    body[:,1] += front*(-.00092*region(.031,1.717,.013,.0035)
                       +.00055*region(.032,1.708,.012,.003))
    body[:,2] += front*(.0012*region(.033,1.717,.012,.003)
                        +.00045*region(.031,1.705,.015,.006))
    # Reduce ear flare without flattening the helix.
    body[:,0] -= np.sign(x)*.006*ramp(u,.072,.089)*bell(y-1.688,.029)*ramp(u,.15,.1)


def round_cranium(body, faces, skin, tex, uvs):
    """Split shared crown edges with Hermite midpoints. Keep UV seams independent."""
    selected = (body[:,1]>1.746) | ((body[:,1]>1.652)&(body[:,2]<-.012))
    a,b,c = body[faces].transpose(1,0,2)
    normals = np.zeros_like(body)
    area = np.cross(b-a,c-a)
    for k in range(3):
        np.add.at(normals,faces[:,k],area)
    normals /= np.maximum(1e-10,np.linalg.norm(normals,axis=1,keepdims=True))
    points,weights,charts = list(body),list(skin),list(tex)
    mid,uv_mid = {},{}
    new_faces,new_uv = [],[]
    def split(ids,cache,values,shape=False):
        i,j = sorted(ids)
        if (i,j) not in cache:
            avg = (values[i]+values[j])*.5
            if shape:
                d = values[j]-values[i]
                ni,nj = normals[i],normals[j]
                avg += (nj*(d@nj)-ni*(d@ni))*.125
                weights.append((skin[i]+skin[j])*.5)
            cache[i,j] = len(values)
            values.append(avg)
        return cache[i,j]
    for f,t in zip(faces,uvs):
        active = selected[f]
        if active.sum()<2:
            new_faces.append(f)
            new_uv.append(t)
            continue
        if not active.all():
            first = (int(np.argmin(active))+1)%3
            f,t = np.roll(f,-first),np.roll(t,-first)
        for tri,cache,values,out in [(f,mid,points,new_faces),(t,uv_mid,charts,new_uv)]:
            i,j,k = tri
            ij = split((i,j),cache,values,values is points)
            if active.all():
                jk = split((j,k),cache,values,values is points)
                ki = split((k,i),cache,values,values is points)
                out.extend([(i,ij,ki),(ij,j,jk),(ki,jk,k),(ij,jk,ki)])
            else:
                out.extend([(i,ij,k),(ij,j,k)])
    return tuple(map(np.asarray,(points,new_faces,weights,charts,new_uv)))

def relax_crown(body,faces):
    """Use a local plane fit to suppress ripples between sparse original skull rings."""
    from scipy.spatial import cKDTree
    x,y,z = body.T
    mask = np.maximum(ramp(y,1.738,1.765),ramp(y,1.65,1.69)*ramp(z,.004,-.034))
    area = np.cross(body[faces[:,1]]-body[faces[:,0]],body[faces[:,2]]-body[faces[:,0]])
    normals = np.zeros_like(body)
    for k in range(3):
        np.add.at(normals,faces[:,k],area)
    normals /= np.maximum(1e-10,np.linalg.norm(normals,axis=1,keepdims=True))
    ids = np.where(mask>0)[0]
    dist,near = cKDTree(body).query(body[ids],k=48)
    offsets = body[near]-body[ids,None]
    similarity = np.einsum('ijk,ik->ij',normals[near],normals[ids])
    weights = bell(dist,.011)*ramp(similarity,.60,.94)
    # Compensate for the curvature of an approximately 95 mm radius skull.
    displacements = np.einsum('ijk,ik->ij',offsets,normals[ids])+dist**2/.19
    amount = (displacements*weights).sum(1)/weights.sum(1)
    body[ids] += normals[ids]*(mask[ids]*amount)[:,None]
