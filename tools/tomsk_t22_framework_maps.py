from PIL import Image,ImageDraw,ImageFont
from pathlib import Path
import json
D=Path(__file__).resolve().parents[1]/'docs/tomsk-t22-world-framework'
r=json.loads((D/'coverage.json').read_text('utf8'));area=r['city_area_m2'];a=r['area_by_category']
from tomsk_t22_framework import PALETTE
names={'water':'Вода','wetland':'Болота и влажные зоны','building_exclusion':'Контуры зданий (исключения)','provisional_building_exclusion':'Предварительные контуры','road_surface':'Дороги, реальный слой T7/T15','bridge_surface':'Мостовая поверхность','pedestrian_surface':'Пешеходное покрытие','rough_transport_surface':'Грунтовые пути / покрытие','pedestrian_area':'Пешеходные площади OSM','vehicle_area':'Транспортные площадки OSM','parking_mapped':'Парковки OSM','parking_mapped_runtime':'Парковочные поверхности T10','sports':'Спортплощадки','playground':'Игровые площадки','sport_or_yard_runtime_surface':'Площадки T10','yard_runtime_surface':'Площадки T18','courtyard_mapped':'Дворы по OSM','education':'Учебные территории','health_social':'Медицина и соцобъекты','civic_institution':'Общественные территории','cemetery':'Кладбища','fuel_service':'АЗС и сервис','transport_facility':'Транспортные территории','commercial':'Торговля','park_recreation':'Парки и отдых','mapped_grass':'Газоны / травяные территории','mapped_woodland':'Лес и древесность','mapped_scrub':'Кустарниковая растительность','natural_open':'Открытая природная поверхность','industrial':'Промзоны','allotment_garden':'Сады и участки OSM','agriculture':'Сельхозтерритории','garages':'Гаражи','residential_private_mapped':'Частная жилая (явный тег)','residential_private_inferred':'Частная жилая (оценка типа)','residential_multi_mapped':'Многоквартирная (явный тег)','residential_multi_inferred':'Многоквартирная (оценка типа)','residential_unspecified':'Жилая без уточнения','other_mapped_landuse':'Прочее известное назначение','mapped_other_unspecified':'OSM: прочее неуточнённое','unknown_unspecified':'Неизвестно / нет данных'}
w=Path('C:/Windows/Fonts')
def font(s,b=False):return ImageFont.truetype(str(w/('segoeuib.ttf' if b else 'segoeui.ttf')),s)
im=Image.new('RGB',(1740,1260),'#1a1f22');d=ImageDraw.Draw(im);d.text((24,16),'ТОМСК  /  T22 пространственный каркас',font=font(37,True),fill='#faf6eb')
unk=a.get('unknown_unspecified',{}).get('area_m2',0)
d.text((24,75),f'Весь игровой полигон • {area/1e6:.2f} км² • неизвестно {unk/1e6:.2f} км² ({100*unk/area:.1f}%)',font=font(21),fill='#c0d0d0')
pic=Image.open(D/'T22-categories.png').resize((1000,1074),Image.Resampling.NEAREST);im.paste(pic,(19,112))
d.text((1025,113),'ГЛАВНЫЕ КАТЕГОРИИ',font=font(19,True),fill='#faf6eb')
rows=sorted(a.items(),key=lambda i:-i[1]['area_m2'])
# Full legend fit 42 rows at 25 px, with compact areas and no unlabelled colors.
for j,(key,data) in enumerate(rows):
 y=149+j*25
 if y>1190:break
 d.rectangle((1027,y,1047,y+16),fill='#'+PALETTE.get(key,'a0a0a0'))
 d.text((1061,y-2),names.get(key,key),font=font(15),fill='#f4f4ed')
 d.text((1653,y-2),f'{data["area_m2"]/1e6:.3f}',font=font(15),fill='#c0d0d0',anchor='ra')
d.text((1654,113),'км²',font=font(15),fill='#a8b8b8',anchor='ra')
d.text((24,1213),'Семантическая GIS-карта, не перекрашивание мира. Границы OSM и текущих поверхностей; оценочные территории отдельно помечены.',font=font(16),fill='#b5c5c5')
im.save(D/'T22-city-map.jpg',quality=93,optimize=True)
im=Image.new('RGB',(1180,1260),'#1a1f22');d=ImageDraw.Draw(im);d.text((24,18),'T22  /  степень достоверности',font=font(33,True),fill='#faf6eb');d.text((24,65),'Источники не превращаются в вымышленную кадастровую точность.',font=font(18),fill='#c0d0d0')
pic=Image.open(D/'T22-confidence.png').resize((930,999),Image.Resampling.NEAREST);im.paste(pic,(120,102))
legend=[('72b48d','OSM: mapped'),('ccad65','Название/тип выведены'),('525d67','Контуры зданий'),('a188b4','Предварительный контур'),('8ec2d6','Слой игры (derived)'),('555962','Неизвестно')]
for i,(c,t) in enumerate(legend):
 x=24+(i%3)*390;y=1130+(i//3)*37;d.rectangle((x,y,x+24,y+19),fill='#'+c);d.text((x+32,y-1),t,font=font(16),fill='#f5f2e7')
im.save(D/'T22-confidence-map.jpg',quality=92,optimize=True)
