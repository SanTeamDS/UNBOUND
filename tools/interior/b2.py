from pathlib import Path
exec((Path(__file__).parent/'bounds.py').read_text().split(' for y in range')[0].replace('if p[\'material\'] not in (0,1,2,3)','if p[\'material\'] != 1'))
for mask in [(abs(yy-180)<30)&(xx<150)&(xx>95),(abs(xx-455)<40)&(yy<350)&(yy>305)]:
 print(np.unique(np.round(np.column_stack([xx,yy,x])[mask],3),axis=0)[:36])
