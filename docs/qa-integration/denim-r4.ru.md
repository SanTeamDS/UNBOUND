# Denim R4 · проверка кандидата

Godot 4.8 stable 6b1d9928d, Jolt, headless, 60 Гц. В отдельную копию godot без .godot добавлены в корень Foundation.glb, Denim.glb, check.gd из character-lab/denim-r4. При первом запуске редактор сообщил Safe save failed. Повторный чистый импорт с локальной копией движка, маркером _sc_ и отдельными каталогами HOME, APPDATA и XDG прошёл без ERROR.

| Тест | Результат |
| --- | --- |
| check.gd, Foundation | 55 костей, 2 меша, 29 636 треугольников |
| check.gd, Denim | 55 костей, 8 мешей, 59 596 треугольников |
| character_smoke | 15/15 |
| WorldIntegrationTest | 25/25 |
| DrivingLabTest | 0 сбоев |
| walk.gd | 126 шагов симуляции, 21 кадр для просмотра |

check.gd проверяет единый скелет, привязки мешей и сумму весов. Три регрессионных теста выполнялись со штатным игроком. При завершении WorldIntegrationTest и DrivingLabTest остались сообщения об утечках RID и ObjectDB. Логи находятся в build/denim-r4/clean-*.log.

Для проверки шага скопировать walk.gd и character-lab/original-human-R4/original_body_retarget.gd в корень той же временной копии. Запустить Godot с --headless --fixed-fps 60 --script res://walk.gd -- и абсолютным путём к build/denim-r4/stride.json. Оставить данные поз внутри рабочей копии. Использован native_gait, скорость 1,52 м/с, библиотека kevin_ground_native.res из проекта. Сведения о происхождении и правах на игровые клипы остаются в game/player/provenance.

[Шаг](../../character-lab/denim-r4/Walk.gif) показан на месте без контроллера и коррекции опор. [Ракурсы](../../character-lab/denim-r4/Turn.png) и [позы](../../character-lab/denim-r4/Motion.png) получены растеризацией GLB на CPU. В глубоком сгибе есть пересечения одежды у таза и плеча. Контакты с уступом, полом и Sport, переходы и работа на устройстве не подтверждены. Hatch и Offroad не включались.
