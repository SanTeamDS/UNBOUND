# Проверки UNBOUND 0.9.0

[Архитектура](README.md) · [Игра](../../README.md) · [Карта Томска](../README_TOMSK_MAP.md)

В финальных прогонах прошли **44 разных сценария**. Из них 40 проверены на чистой копии с повторным запуском двух исправленных тестов. Ещё четыре стенда физики проверены отдельно после правки Drift. Движок Godot 4.8 stable, Windows, Jolt, 60 Гц. Проверки headless запускались с раздельными профилями.

Для быстрого повторения из корня выполните `python tools/check_game.py --import-project --suite both`. Это 12 сценариев, включая три обязательных и три проверки Томска. Для одного набора выберите `--suite core` или `--suite tomsk`. Скрипт проверяет код возврата и сообщения об ошибках движка. Список расширенного прогона приведён ниже, имена соответствуют путям в [godot/tests](../../godot/tests/).

| Каталог | Пройденные сценарии |
| --- | --- |
| integration | `NativeCabinR4WorldAudit`, `NativeSeatedContactAudit`, `CityGraphicsTest`, `ComponentContracts`, `DriveGesturesTest`, `DrivingLabTest`, `RiversideParkingTest`, `RootRealSeatAudit`, `SettingsAssistProfileTest`, `SettingsMenuTest`, `SettingsMigrationTest`, `SettingsTest`, `TomskT22T23JoinTest`, `TomskT22ZonesTest`, `TomskT23WalkTest`, `VehicleAdapterTest`, `VehicleCityRouteTest`, `VehicleSessionTest`, `VehicleTuningTest`, `WeatherCycleTest`, `WeatherFrontTest` |
| audio | `TestVehicleAudio` |
| camera | `WorldCameraTest` |
| input | `ControlProfileValidationTest`, `WorldInputTest` |
| migration | `character_motion_route`, `character_smoke`, `LabSwitchTest`, `parkour_actual_airborne`, `WorldIntegrationTest` |
| night | `LightingQualityTest` |
| physics | `axles`, `clutch_response`, `drivetrain`, `profile_shift`, `steering_response`, `tire_flex`, `drift_angle`, `drift_rain`, `drift_transition`, `p0_profiles` |
| ui | `MainMenuTest`, `RadialFlowTest`, `WorldPauseTest` |

## Что проверено

- Персонаж 15/15, World 27/27, DrivingLab без отказов. Маршрут движения 23/23, 1 983 кадра, 109 065 измерений костей. Настройки 277 проверок. Круговое меню 33 проверки в отдельном профиле с подстрокой `T21-wheel` в пути.
- До изменения поведения побайтно совпали логи семи сценариев до и после разделения функций. Сравнивались drivetrain, clutch_response, axles, steering_response, profile_shift, character_motion_route и parkour_actual_airborne. В обоих запусках profile_shift обнаруживал 30 отклонений. Отдельная правка связала коррекцию сцепления в Drift с включённым помощником. После неё отклонений нет, включая дождь. Стенд p0_profiles прошёл 24 комбинации модели, покрытия и режима.
- В RootRealSeatAudit разделены обычная попытка выхода, которая требует остановки, и нажатие в HUD, которое разрешает выход в движении после проверки условий. Выше 22 м/с нажатие отклоняется. Все 25 проверок прошли. DriveGesturesTest отдельно проверяет выход на ходу, отмену при появлении преграды и торможение до остановки.
- Аудит салона теперь вызывает игровую позу вместо экспериментальной. В прежней копии максимальная высота колена над тазом была 17,2 см. На игровой позе до правки было 14,6 см, после правки 8,9 см при пороге 10 см. Минимальная высота обуви в конечной позе 30,57 см при уровне коврика 30 см. Проверены 169 кадров входа и 157 выхода. На отдельном стенде руля 364 проверки, включая 362 измерения хвата.
- Томск прошёл 39 контрольных точек T22, 54 407 проверок T23 и 365 проверок совместимости. Совпадение сектора не доказывает физическую доступность маршрута.

## Кадры реальной сцены World на ПК

Godot Forward+, Vulkan, RTX 4060 Laptop GPU. Кадры получены через NativeActualSeatCapture с параметрами `--fixed-fps 30` и `-- --capture-probe --capture-out <каталог>`. Это выборка фаз анимации. Она не измеряет FPS. Для дополнительного ракурса синхронизируется положение камеры перед принудительным рендером кадра.

| Вход | Переход в салон |
| --- | --- |
| ![Вход](qa-090/boarding.jpg) | ![Переход](qa-090/transition.jpg) |
| ![Вид из салона](qa-090/cabin.jpg) | ![Выход](qa-090/exit.jpg) |

**Остаётся проверить вручную** положение левой кисти у колена и дверной ручки во время разворота, зазоры у торпедо и порога, контакт обуви с педалями. Объём кузова включает салон. Пересечение этого объёма внутри машины учитывается отдельно от проникновения сквозь пол. Sport сохраняет явное разрешение незавершённой посадки. Новых профилей для Hatch и Offroad нет.

## Сборки

- Windows x64. Чистый импорт и экспорт успешны. Запуск EXE в меню без экрана завершился с кодом 0. WorldIntegrationTest на экспортированном PCK через Godot прошёл 27/27 с обычной очисткой сцены. При принудительном завершении World через `--quit-after 200` остаются сообщения движка об AudioStreamWAV в памяти. Тесты с выгрузкой мира дают микшеру завершить воспроизведение.
- Android Preview. Проверены имя пакета, версия, 84 дополнительных файла, выравнивание ZIP 16 КБ и подписи APK v2/v3. Перед подписанием восстановлен недостающий путь themed_icon.xml из шаблона 4.8 с тем же содержимым, что у icon.xml. Запуска и замера производительности на физическом Android не было.

---

## Архив первичного аудита до исправлений

Локальная рабочая версия при `c1ff1b8` с незакоммиченными изменениями. Godot `4.8.stable.official.6b1d9928d`, Jolt, Windows, headless. Из `godot/` сделана отдельная копия без каталога `.godot`. Чистый импорт завершился с кодом 0. Исходные скрипты, сцены, шейдеры и конфигурация проекта в копии сверены с рабочими. Профили Godot изолированы от настроек пользователя.

**27 разных сценариев, 25 с нулевым кодом выхода, 2 с ненулевым.** Повторные запуски не добавлены к числу сценариев. В одном тесте с кодом 0 Godot сообщил об ошибке очистки аудиоресурсов. Это выборочная проверка действующей архитектуры. Она не включает сборку APK, просмотр анимации на экране, проверку GPU или замер производительности на Android.

## Расхождения, которые следует учесть до рефакторинга

1. **Политика выхода из машины.** [RootRealSeatAudit](../../godot/tests/integration/RootRealSeatAudit.gd) дважды завершился с кодом 3. После разгона примерно до 9,2 м/с тест нажимает EXIT и через четыре тика ожидает `drive`. Не прошли проверки запрета высадки на ходу, последующей остановки и обычного выхода с дверью. После первого расхождения две следующие проверки уже идут из другого состояния. Это не три независимо доказанных дефекта тормозов и двери.

   [Требования к анимациям](../../godot/game/player/provenance/ANIMATION_REQUIREMENTS.md) описывают запрет. В рабочем коде [World.interact](../../godot/game/World.gd#L584) вызывает `try_exit(true)`. [VehicleSession._motion_exit_sample](../../godot/game/interaction/VehicleSession.gd#L384) проверяет горизонтальную скорость до 22 м/с, вертикальную скорость, наклон, вращение, опору минимум трёх колёс, дверь и место выхода. [DriveGesturesTest](../../godot/tests/integration/DriveGesturesTest.gd#L85) прямо требует разрешить короткое нажатие при подходящих условиях, отклонить запрос при 23 м/с, отменить при препятствии и остановить машину при удержании. Все его игровые проверки прошли.

   Первое решение команды — какой вариант считать целевым. Если сохраняется выход на ходу, обновить текст требований и разделить проверки короткого нажатия и удержания. Если требуется полный запрет, привести в соответствие обработчик и тест жестов. В обоих вариантах сохранить самостоятельный сценарий обычной высадки из остановленной машины.

2. **Положение коленей в Sport.** [NativeCabinR4WorldAudit](../../godot/tests/integration/NativeCabinR4WorldAudit.gd#L135) повторно завершился с кодом 1. При фазе выше 0,97 максимум высоты колена над тазом в локальной системе машины составил около 0,1722 м при входе и 0,1718 м при выходе. Требуется меньше 0,10 м. Это [проверка по положению костей](../../godot/tests/integration/NativeCabinR4WorldWitness.gd#L114), она не измеряет проникновение треугольников тела. Первые 20 проверок передачи управления и отмены прошли. Минимальный зазор обуви над улицей составил около 0,7 и 1,6 мм соответственно. Профиль Sport остаётся экспериментальным. Не снижать порог ради прохождения теста.

3. **Завершение звука.** [DriveGesturesTest](../../godot/tests/integration/DriveGesturesTest.gd) вернул 0, но при завершении Godot сообщил о 10 оставшихся экземплярах и 5 ресурсах. Повтор с `--verbose` показал `AudioStreamWAV` и `AudioStreamPlaybackWAV`, в том числе звуки сиденья, двери, окружения и двигателя. Число зависит от запуска. Тест вызывает `quit` сразу после отключения звука автомобиля. Проверить отдельно освобождение мира и завершение воспроизведения через несколько кадров. Для вывода о накоплении памяти во время игры нужен повторяемый цикл без завершения процесса.

4. **Томск.** [TomskMainMaskTest](../../godot/tests/integration/TomskMainMaskTest.gd#L9) подтвердил совпадение 8 из 8 масок. Его эталонный вызов `Image.load_from_file` дал восемь предупреждений об экспорте. Они относятся к способу чтения эталона в тесте. T22 без входного файла завершился с кодом 2. С предусмотренными флагом и [набором данных](../tomsk-t22-world-framework/query-fixtures.json) прошли 39 запросов, проверка границы и кэша. T23 сообщил о 54 407 проверках и пустом списке ошибок.

## Остальные результаты

| Набор | Сценарии с кодом 0 |
|---|---|
| `migration` | `character_smoke` 15/15, `WorldIntegrationTest` 27/27, `character_motion_route` 23/23, `parkour_actual_airborne` 17/17 |
| `integration` | `DrivingLabTest`, `VehicleAdapterTest` 30/30, `VehicleSessionTest` 24/24 на тестовых маркерах, `VehicleCityRouteTest` 9/9, `VehicleTuningTest`, `SettingsMigrationTest`, `SettingsAssistProfileTest`, `CityGraphicsTest`, `WeatherFrontTest`, `TomskMainMaskTest`, `TomskT22ZonesTest`, `TomskT23WalkTest`, `DriveGesturesTest` с оговоркой выше |
| `physics` | `tire_flex`, `clutch_response`, `axles`, `steering_response` |
| `input`, `ui`, `audio` | `WorldInputTest`, `WorldPauseTest`, `MainMenuTest`, `TestVehicleAudio` |

Маршрут персонажа измерял реальное состояние скелета в симуляции. Получено 1 983 выборки кадров и 109 065 выборок костей, без некорректных базисов и нарушений проверяемых длин конечностей. Это не визуальная приёмка позы. Успех теста с тестовыми маркерами не отменяет результат аудита Sport.

## Воспроизведение

Из корня проекта в отдельном сеансе PowerShell с Godot 4.8 stable. Для полной проверки нужны локально предоставленные исходные ресурсы персонажа. Скрипт создаёт новую копию и профиль внутри игнорируемого каталога сборки.

```powershell
$engine = (Resolve-Path 'build/engine48/Godot_v4.8-stable_win64_console.exe').Path
$audit = Join-Path $PWD ('build/architecture-check-' + [guid]::NewGuid())
$project = Join-Path $audit 'godot'
$profile = Join-Path $audit 'profile'
New-Item -ItemType Directory -Path $project,$profile | Out-Null
Get-ChildItem godot -Force -Exclude '.godot' | Copy-Item -Destination $project -Recurse
$env:HOME = $env:USERPROFILE = $env:APPDATA = $env:LOCALAPPDATA = $profile
$env:XDG_DATA_HOME = $env:XDG_CONFIG_HOME = $env:XDG_CACHE_HOME = $profile
& $engine --headless --path $project --import
if ($LASTEXITCODE) { throw 'Ошибка импорта' }
$flags = @('--headless', '--path', $project, '--fixed-fps', '60', '--script')
& $engine @flags res://tests/migration/character_smoke.gd
& $engine @flags res://tests/migration/WorldIntegrationTest.gd
& $engine @flags res://tests/integration/DrivingLabTest.gd
$fixture = (Resolve-Path 'docs/tomsk-t22-world-framework/query-fixtures.json').Path
& $engine @flags res://tests/integration/TomskT22ZonesTest.gd -- --tomsk-t22-zones "--fixture=$fixture"
```

Для остальных строк заменить путь после `@flags` на `res://tests/<набор>/<сценарий>.gd`. Для независимого повторения каждого аудита Sport и жестов начинать с нового пустого каталога профиля. Проверять и код возврата, и журнал. Локальные журналы аудита находятся в `build/architecture-audit-01/`. Это не история старых сборок и не данные устройства.
