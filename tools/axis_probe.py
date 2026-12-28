import bpy
for n in ['C4_v60_Front_L_Tire','C4_v60_Rear_L_Tire','C1_Sport_exterior_body','C3_v53_ExhaustCollar_L','C3_v53_FrontBumper_Something']:
 o=bpy.data.objects.get(n)
 if o:
  ps=[o.matrix_world@v.co for v in o.data.vertices]
  print(n,[(min(p[i] for p in ps),max(p[i] for p in ps)) for i in range(3)])
