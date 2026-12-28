"""Software triangle rasterizer for original 3D geometry. No external art input."""
import numpy as np
def raster(xy,faces,w,h,batch=150):
 for offset in range(0,len(faces),batch):
  points=xy[faces[offset:offset+batch]]
  low=np.maximum(np.floor(points.min(1)).astype(int),[0,0]);high=np.minimum(np.ceil(points.max(1)).astype(int),[w-1,h-1])
  dims=np.maximum(0,(high-low+1));count=dims.prod(1);total=count.cumsum()
  if not len(total) or not total[-1]:continue
  t=np.repeat(np.arange(len(count)),count);sample=np.arange(total[-1])-(total-count)[t]
  x=sample%dims[t,0]+low[t,0];y=sample//dims[t,0]+low[t,1]
  ab=points[:,1]-points[:,0];ac=points[:,2]-points[:,0];q=np.c_[x+.5,y+.5]-points[t,0]
  det=ab[:,0]*ac[:,1]-ab[:,1]*ac[:,0];d=np.where(abs(det[t])>1.e-8,det[t],1.0)
  u=(q[:,0]*ac[t,1]-q[:,1]*ac[t,0])/d;v=(ab[t,0]*q[:,1]-ab[t,1]*q[:,0])/d
  ok=(u>=-1.e-6)&(v>=-1.e-6)&(u+v<=1.000001)&(abs(det[t])>1.e-8)
  if ok.any():yield y[ok],x[ok],t[ok]+offset,np.stack((1-u[ok]-v[ok],u[ok],v[ok]),axis=1).astype('f4')
