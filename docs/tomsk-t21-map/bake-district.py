"""Cache district geometry as GPU-friendly line batches per 500 m cell and road hierarchy, clipped to tile boundaries."""
from pathlib import Path
import struct
O=Path(__file__).resolve().parent
def clip(x,y,u,v,l,t,r,b):
 dx=u-x;dy=v-y; low,hi=0.,1.
 for a,k in ((-dx,x-l),(dx,r-x),(-dy,y-t),(dy,b-y)):
  if a==0:
   if k<0:return None
  else:
   n=k/a
   if a<0:low=max(low,n)
   else:hi=min(hi,n)
   if low>=hi:return None
 return x+low*dx,y+low*dy,x+hi*dx,y+hi*dy
def bake():
 raw=(O/'module/Streets.t21').read_bytes();at=12+struct.unpack_from('<I',raw,8)[0];off=struct.unpack_from('<1721I',raw,at)
 W,D=19827.137455,21293.931121;chunks=[];count=0
 for cell in range(1720):
  at=off[cell];n=struct.unpack_from('<H',raw,at)[0];at+=2
  groups=[bytearray() for _ in range(5)];left=-W*.5+(cell%40)*500;top=-D*.5+(cell//40)*500
  for _ in range(n):
   eid,nid,rank,ln=struct.unpack_from('<IHBH',raw,at);at+=9;pts=struct.iter_unpack('<ffh',raw[at:at+10*ln]);at+=10*ln
   old=next(pts)
   for q in pts:
    s=clip(old[0],old[1],q[0],q[1],left,top,left+500,top+500)
    if s and rank>=1:
     groups[rank].extend(struct.pack('<ffff',*s));count+=1
    old=q
  assert at==off[cell+1]
  chunks.append(b''.join(struct.pack('<I',len(g))+g for g in groups))
 pos=8+4*1721;offsets=[]
 for c in chunks:offsets.append(pos);pos+=len(c)
 (O/'module/District.t21').write_bytes(b'T21L'+struct.pack('<I',1)+struct.pack('<1721I',*(offsets+[pos]))+b''.join(chunks))
 print('District road batch: %d clipped segments, %d bytes'%(count,pos))
if __name__=='__main__':bake()

