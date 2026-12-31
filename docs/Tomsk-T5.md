# UNBOUND — Томск T5: реальная дорожная сеть в World

**Статус:** готовая интеграционная белая геометрия, не финальная геодезия дорог. Масштаб 1:1, реальные контуры города/гидрография T3 и здания T4 сохранены. Выбор карты Томск в World теперь подключает TomskRoaded; прежние T3/T4 варианты доступны для QA через --tomsk-t3-baseline / --tomsk-t4-baseline. Нет новых текстур, физика автомобиля сохранена.

## Геометрия и доказательность

OSM snapshot 2026-12-31T21:11:20Z. Географический граф: 62 897 сегментов, 46 798 узлов, 803 пространственных сектора и 771 уникальный владелец, 71 389 межсекторных ссылок. 1 284 исходных отношения правил поворота, 72 сохранённые highway areas (321 сегмент периметров не маршрутизируется), полный source tags. Граф доступен по сектору и edge id в TomskRoads, с кэшем до 6 владельцев; маршрутизатор/автоуправление в игре не утверждены.

Рендер: TomskRoads.t5r, 798 секторов, 1 450 492 треугольника, 20 770 860 bytes. Объединение плановых полос и вычитание текущих контуров T4, затем разделение по точной T3 dry геометрии, 18мм визуального offset. Пешеходные и автомобильные полосы, охристые кандидаты для проверки, маркеры неизвестной вертикали. Физически обычные дороги опираются на единственный существующий слой Jolt 33: не создаётся дублирующий road collider. Точные строительные продольные профили не выдаются за измеренные; 60 585 candidate control profiles доступны в географических данных, но не навязаны рельефу без проверки выемки/насыпи.

**Аптекарский мост** (OSM 28527500, edge2095) — отдельно маркированный инженерный provisional candidate. Реальная ось 42.516м; моделируется 6м проезжей части от двух OSM lanes, а не утверждённая фактическая ширина моста. Концы согласованы с текущим сухим T3 рельефом, расчётный max longitudinal grade 6.14%, cross 2.75%; условная толщина для проверки 0.20м (не геодезия и не утверждение о реальной конструкции). Минимальный расчётный габарит верх–T3 вода 0.927м, условный низ–вода 0.727м, условный низ–T3 банк 0.379м. Абсолютная отметка палубы не установлена. Никаких выдуманных опор/пилонов. Только T5 заменяет сектор 776: вырезано 207.072m² пересекающегося dry support, добавлено 1368 bridge deck triangles и реальные вычисленные dry retaining closure faces; dry/deck overlap 0 в double-precision, одна физическая terrain опора, без второго коллайдера. Пешеходные палубы, перила и остальные мосты не выдуманы.

Коммунальный мост и другие конфликтные структуры честно остаются на проверке. Для Коммунального выявлено недостаточное пространство относительно существующих нижних дорог при допустимом уклоне; нельзя просто поднять палубу произвольно. Детали и официальные источники — docs/tomsk-t5/BRIDGE-RESEARCH.md, evidence.json, bridge-dsm-profile-summary.json, bridge-candidate.json, kommunalny-diagnostic.json.

## Проверки

- Actual World T5 Road QA 14/14. T4-на-T5 независимо: 21/21. Реальный Sport проезжает двусторонне OSM way361059539 через секторный стык, без потери опоры; максимальное расхождение Jolt/skin после 18мм offset 0.0000395м.
- Actual World Bridge QA 7/7: 39 фактических поперечных ray samples, один collider; max Jolt 0.06мм / skin 0.03мм; два полных проезда Аптекарского, dry–water–dry, без потери колёс, без reset. По шести контрольным стыковым интервалам максимальная разница 1.92мм (включает физический уклон). Это валидация игрового кандидата, не измерение реального сооружения.
- Source/base pack независимо проверены: 1 449 149 исходных треугольников, нулевые dry support gaps>tolerance, sector overruns и существенные несовпадения швов; 47 микроскопических float32 plan-degeneracies затем удалены. Новая мостовая вставка отдельно проверена точным геометрическим и Jolt тестом.
- Базовые регрессии character_smoke, WorldIntegrationTest, DrivingLabTest, LabSwitchTest, PolygonFleetTest — EXIT0. Независимые T3 (18/18), StructuralQuality (16/16), TomskFlatTest (47/47), TomskRefinementTest (26/26) перед локальным T5-патчем, базовые ресурсы не менялись.
- Windows Desktop и Android **тестовый PCK** экспортированы; оба смонтированы и проверены exact SHA road/graph, BridgeData, OSM attribution. Не Android install, не подтверждение FPS на телефоне. Доступны local QA artifacts, не отправлены в сеть.
- Четыре действительных World/Vulkan Forward+ кадра в docs/tomsk-t5/world-views (1920×1129): full overhead, горизонтальный ground 1.70м, близкий oblique, Аптекарский мост. QA кадры не заменяют реальный контроль.

## Что оставить на геометрическую доводку T6

Отдельно проверять реальные source-axis XY конфликты с T4/водой, candidate-width overlaps, ожидаемое различие слоёв, T2 vs GEDTM/лазерную аномалию, фактические выемки и насыпи, shared junction profiles, проёмы, полноценные мосты/тоннели. Handoff summary + triage JSON, исходные координаты, OSM IDs, правила действий. Не выравнивать карту наугад и не удалять дома только по buffer overlap. Непроверенные мостовые высоты остаются unknown, актуальный рабочий Аптекарский не выдаётся за измеренный. После T6 повторить full terrain/road/building/hydrology collision и independent checks.

## Воспроизведение

Данные игры локальны: TomskRoads.t5r, TomskRoadGraph.t5g, TomskBridgeData.tres, протокол в tools и PREPARATION.md. В свежем checkout восстановить исходные owner chunks без сети:
1. python tools/tomsk_t5_restore_inputs.py (из tracked graph pack; проверено восстановление всех 771 chunks и 62 897 exact edges с SHA).
2. С установленными numpy, scipy, Shapely 2.1, pyproj и зависимостями T2 — python tools/tomsk_roads.py, python tools/tomsk_road_graph.py.
3. python tools/tomsk_bridge_apply.py --candidate-file docs/tomsk-t5/bridge-candidate.json. Протокол отказа при несовпадении T2/T3/T4, источника и геометрии. Выход в build/tomsk_t5_integration; только после всех тестов копировать TomskRoads.final.t5r как TomskRoads.t5r, TomskRoadGraph.t5g, TomskBridgeData.tres в godot/game/world/tomsk/.
4. Godot 4.8 headless: TomskRoadsTest.gd -- --fixtures=<docs/tomsk-t5/physics-fixtures.json>; TomskProvisionalBridgeTest.gd. Для ракурсов: TomskRoadsViews.gd -- --t5-render-views --t4-render-views --output=<folder>. На Windows для тестов установить отдельные APPDATA, LOCALAPPDATA, HOME, XDG_DATA_HOME, XDG_CONFIG_HOME.

Подготовка исходного OSM сохраняется в docs/tomsk-t5/roads.osm.json.gz, roads.overpassql, roads.manifest.json; ODbL 1.0, © OpenStreetMap contributors. Copernicus GLO-30, GEDTM30 CC BY 4.0, NASA/NSIDC ATL08 — сведения об источниках и NOTICE в репозитории. Закрытых фото/3D-моделей здесь нет. Локальный build кэш и PCK/APK не относятся к исходному Git snapshot.
