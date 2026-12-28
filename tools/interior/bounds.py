from pathlib import Path
exec((Path(__file__).parent/'wheels.py').read_text().split('old=np')[0].replace('H/\'original.glb\'','view/\'sport97.glb\''))
o=np.array([-.355,1.26,.3])
for p in d['meshes'][0]['primitives']:
 if p['material'] not in (0,1,2,3):continue
 print(p['material'])
 x=unpack(p['attributes']['POSITION'])
 x=x[(x[:,2]<.17)&(x[:,2]>-.86)&(x[:,1]>1.02)&(x[:,1]<1.46)&(x[:,0]<.16)]
 u=x-o
 z=-u[:,2]*.995-u[:,1]*.09983
 xx=528+526*u[:,0]/z
 yy=297-526*(.995*u[:,1]-.09983*u[:,2])/z
 for y in range(0,361,40):
  mask=(abs(yy-y)<16)&(xx>-50)&(xx<355)
  if not mask.any():continue
  t=x[mask];v=xx[mask]
  if p['material']==2:
   print(y,[(round(float(v[i])),t[i].round(3).tolist()) for i in [np.argmin(abs(v-y*.5-25)),np.argmin(abs(v-265-y*.22))]])
  else:print(y,round(min(v)),round(max(v)))
 for ax in [-.6,-.4,-.2,0]:
  mask=(abs(x[:,0]-ax)<.035)&(x[:,2]<-.39)&(yy>265)&(yy<360)
  if mask.any():
   t=x[mask];v=yy[mask];print(ax,round(min(v)),round(max(v)),np.round(t[v.argmin()],3))
