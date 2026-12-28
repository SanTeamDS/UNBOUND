from window import *
from scipy.spatial import ConvexHull
for group in [78,150]:
 e=edges[gid[edges[:,0]]==group]
 q=coords[e.ravel()]
 outer=coords[gid==group]
 hull=ConvexHull(outer[:,1:])
 h=hull.equations
 d=-(q[:,1:]@h[:,:2].T+h[:,2]).max(1)
 print(group,np.percentile(d,[0,50,90,100]),q[d.argmax()])
