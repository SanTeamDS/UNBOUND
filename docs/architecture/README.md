# UNBOUND 0.9.0 · архитектура и карта функций

[Игра](../../README.md) · [Томск](../README_TOMSK_MAP.md) · [Результаты проверок](QA.md) · [Аудит до изменений](AUDIT.md) · [Правила интеграции](../../AGENTS.md)

В игровом дереве 230 файлов GDScript, 44 440 строк и 2 272 именованных метода. Ещё 288 скриптов в tests включают сценарии, стенды и вспомогательные классы. Самый большой контроллер отвечает за персонажа. Основная модель автомобиля распределена по 25 скриптам в [core](../../godot/vehicles/unbound/core/).

## Как найти реализацию

1. Из корня репозитория запустить `python tools/architecture_map.py` с Python 3.10+ и Git. Открыть локальный [index.html](index.html). После изменения кода повторить генерацию и обновить страницу. Сервер и установка пакетов не нужны.
2. Найти, например, `_powertrain`. Выбрать модуль «Физика и ввод машины», если видна также версия RC12. Ссылка «Код» открывает строку в VS Code. Ссылку на диапазоне строк можно скопировать. Метки под методом ведут к функциям того же класса.
3. Посмотреть исходящие ссылки, потребителей и прямые ссылки из тестов. Для сквозного сценария использовать таблицу ниже. Тест, загружающий только `World.tscn`, может выполнять код десятков скриптов без прямой ссылки на них.

[Генератор](../../tools/architecture_map.py) создаёт локальный `build/architecture/map.js`. На GitHub для навигации используйте таблицы ниже. Ссылки на строки относятся к версии 0.9.0.

## Границы компонентов после рефакторинга

| Зона | Изменение | Куда добавлять поведение |
| --- | --- | --- |
| Двигатель и трансмиссия | `_powertrain` сократился с 235 до 96 строк | [AutomaticShift.requested_gear](../../godot/vehicles/unbound/core/AutomaticShift.gd) выбирает передачу без записи в кузов. В контроллере остались защита оборотов, момент сцепления `_clutch_torque`, предел привода `_limit_drive_torque` и коррекция помощниками `_assist_torque`. |
| Движение персонажа | `_physics_process` сократился с 383 до 32 строк. В контроллере осталось 2 300 строк | Этапы идут от `_consume_frame_input` и `_try_traversal` до `_move_capsule` и `_resolve_landing`. Свободное место проверяет [landing_space](../../godot/game/player/landing_space.gd), траекторию вычисляет [traversal_curve](../../godot/game/player/traversal_curve.gd). |
| Управление и посадка | World сократился с 1 004 до 989 строк | [ExitHold](../../godot/game/interaction/ExitHold.gd) считает четыре последовательных такта остановки и различает отпускание и отмену. VehicleSession проверяет выход и передаёт управление. За положение ног и рук отвечает [поза водителя](../../godot/game/interaction/vehicle_seat_pose.gd). |
| Настройки | Settings сократился с 1 850 до 1 605 строк | [SettingsCatalog](../../godot/shared/SettingsCatalog.gd) описывает параметры, категории, начальные значения и миграцию. Настройки запуска и телеметрия читают каталог без создания меню. |
| Свет и погода | Один владелец окружения в городе | Изменения настроек идут через `apply_environment` в [WorldPresentation](../../godot/game/services/WorldPresentation.gd). Стенд использует [LightingQuality](../../godot/lab/LightingQuality.gd). |
| Запуск и звук | Аудио больше не зависит от карты Томска | [LaunchFlags](../../godot/shared/LaunchFlags.gd) обрабатывает общие флаги. [TomskRuntimeFlags](../../godot/game/world/tomsk/TomskRuntimeFlags.gd) дополняет свою копию параметрами города. |

## Схема действующей сборки

```mermaid
flowchart TD
  P[project.godot] --> M[MainMenu.tscn]
  P --> A[Autoload · ControlProfile и CityAudioFX]
  M -->|_start| W[World.tscn + World.gd]
  W -->|общая сцена| S[DrivingStage.tscn]
  L[DrivingLab.tscn] --> S
  W -->|скрипт наследует| C[CityPreview.gd]
  C -->|наследует| D[DrivingLab.gd]
  L --> D
  D --> H[Settings · HUD · DriverInput · камера]
  D --> V[Sport.tscn + VehicleSpec]
  W --> F[Player + R4]
  W --> I[VehicleSession]
  I --> B[VehicleAdapter]
  B -->|set_command| V
  V --> J[VehicleController · RigidBody3D]
  J --> K[Wheel · тормоза · оси · шины]
  W --> R[WorldPresentation]
  W --> T[Riverside · плоскость · полигон · Томск]
```

Это проект Godot со сценами, наследованием скриптов и сборкой узлов в коде. [World.tscn](../../godot/game/World.tscn) и [DrivingLab.tscn](../../godot/lab/DrivingLab.tscn) инстанцируют один [DrivingStage](../../godot/lab/DrivingStage.tscn). Отдельно действует цепочка наследования скриптов. Просмотр только дерева сцены не показывает созданные в `_ready` объекты.

Порядок запуска важен. [World._ready](../../godot/game/World.gd#L48) связывает атмосферу до `super()`. [CityPreview](../../godot/game/CityPreview.gd) добавляет город и отключает пол. [DrivingLab](../../godot/lab/DrivingLab.gd) выбирает машину, создаёт кузов, ввод, HUD, погоду и меню. Вызов переопределённого `_vehicle_spawn` происходит **до** добавления машины в дерево. В этот момент адаптер должен установить маску опоры, иначе колёса создадутся с другой маской. После возврата мир добавляет персонажа, парковку, сессию и подключает сигналы.

Вне игры [tools](../../tools/) содержит генераторы, подготовку данных, импортеры и диагностику, [character-lab](../../character-lab/) — подготовку модели. [Сборка](../../.github/workflows/build.yml) отделена от игрового дерева. Снимки в `docs`, `QA`, `review`, тестовые проекты в `build` и материалы подготовки не входят в метрики игры. При переносе кода Томска проверить также генераторы. Например, [интегратор слоёв](../../tools/tomsk_t10_t13_integrate.py#L14) ищет точный фрагмент `TomskRoaded.gd` в целевой копии.

## Карта изменений по задачам

| Задача | Где искать и какой путь проходит вызов | Проверки в `godot/tests` |
|---|---|---|
| Запуск, возврат, меню | [MainMenu._start](../../godot/game/ui/shell/MainMenu.gd) → загрузка World → `_ready`. `World.open_pause`, `_return_home`, `_notification` управляют жизненным циклом | `ui/MainMenuTest`, `ui/WorldPauseTest`, `migration/LabSwitchTest` |
| Клавиши, геймпад, касания | [ControlProfile](../../godot/game/ui/ControlProfile.gd) хранит привязки и правки. `World._input` → `_profile_action`. [mobile_controls.sample_controls](../../godot/game/ui/mobile_controls.gd) → `World._process` → `VehicleSession.submit` | `input/WorldInputTest`, `input/ControlProfileValidationTest`, `integration/CityGamepadTest` |
| Ходьба, ступеньки, камера | [player_controller](../../godot/game/player/player_controller.gd) → `set_controls`, `_physics_process`, `_try_step_up`, `_follow_step_support`, `_free_gait_speed`, `_update_camera` | `migration/character_smoke`, `migration/character_motion_route`, `camera/WorldCameraTest` |
| Прыжок, зацеп, приземление | `_find_air_ledge` → [air_grip_sensor](../../godot/game/player/air_grip_sensor.gd) → `_begin_air_catch`, `_tick_air_hang`, `_try_native_path`. `_begin_heavy_impact` проверяет вариант приземления. [native_humanoid.update_pose](../../godot/game/player/native_humanoid.gd#L488) применяет позу | `migration/parkour_actual_airborne`, `migration/parkour_hang_release`, `migration/character_motion_route` |
| Посадка, высадка | [World.interact](../../godot/game/World.gd#L572) → [VehicleSession](../../godot/game/interaction/VehicleSession.gd) → `route_to_door`, `enter`, `try_exit`, `change` → сигнал `state_changed` → `World._ownership`. Адаптер проверяет водителя и нейтраль педалей | `integration/VehicleSessionTest`, `integration/DriveGesturesTest`, оба аудита Sport из [QA](QA.md) |
| Смена автомобиля | [World._vehicle_selected](../../godot/game/World.gd#L422) переподключает ввод, зеркала, свет, звук, настройки и камеру. [RiversideParking](../../godot/game/interaction/RiversideParking.gd) управляет припаркованными кузовами | `integration/RiversideParkingTest`, `integration/VehicleAdapterTest`, `integration/VehicleTuningTest` |
| Сохранение и применение параметров | [LaunchOptions](../../godot/game/ui/shell/LaunchOptions.gd) читает часть профиля. [lab/Settings](../../godot/lab/Settings.gd) → `_restore`, `_change`, `_apply`, `_accept`, `_cancel`, `_save`. `game/ui/WorldSettings.gd` имеет отдельный API и тест, основное меню создаёт DrivingLab | `integration/SettingsMigrationTest`, `integration/SettingsMenuTest`, `integration/CityGraphicsTest` |
| Дождь, вода, качество | [World.apply_weather](../../godot/game/World.gd#L241), `_advance_weather_cycle` → [WeatherProfile](../../godot/game/services/WeatherProfile.gd), `_sync_surface` → [WorldPresentation.sync_driving_stage](../../godot/game/services/WorldPresentation.gd#L363), `sync_city_rt`. Отдельно отслеживать `water_map` у машины и парковки | `integration/WeatherFrontTest`, `integration/WeatherCycleTest`, `integration/RiversideWaterTest` |
| Смена карты и подгрузка | [World.select_map](../../godot/game/World.gd#L699) снимает старые узлы, меняет дальность камеры, опору, спавн и вызывает сброс. Riverside → [native_test_world](../../godot/game/world/native_test_world.gd) → `set_stream_focus`, `_request_cells`, `_build_cell`. Томск использует две позиции | `migration/WorldIntegrationTest`, `integration/VehicleCityRouteTest`, `integration/TomskT21TravelQA` |
| Звук и обратная связь | [CityAudioFX](../../godot/game/audio_fx/CityAudioFX.gd) → `_on_node`, `cue`, `_walk`, `_clear_world`. [VehicleAudio](../../godot/vehicles/unbound/audio/VehicleAudio.gd) → `bind_vehicle`. [GamepadFeedback](../../godot/game/services/GamepadFeedback.gd) → `sample_car`, `clear`, `shutdown` | `audio/TestVehicleAudio`, `input/GamepadFeedbackTest`, `integration/DriveGesturesTest` |

### Как устроена физика машины

В основном `core` 25 скриптов. В [VehicleController](../../godot/vehicles/unbound/core/VehicleController.gd) 1 269 строк и 44 метода. [Wheel](../../godot/vehicles/unbound/core/Wheel.gd) занимает 391 строку. Файл [VehicleSpec](../../godot/vehicles/unbound/core/VehicleSpec.gd) описывает параметры, `VehicleSpec.tres`, `Hatch.tres` и `Offroad.tres` задают модели. [RC12](../../godot/vehicles/unbound/rc12/Comparison.gd) выбирается по сохранённому `physics_model == 1` до входа кузова в дерево. Доработки основной модели не следует автоматически переносить в сравнение.

**Команда.** [DriverInput._physics_process](../../godot/vehicles/unbound/core/DriverInput.gd) вызывает `command_sink` или напрямую `set_command` на стенде. В городе обычный путь проходит через `World._drive` → `VehicleSession.submit_drive_command` → [VehicleAdapter.submit_drive_command](../../godot/game/interaction/VehicleAdapter.gd#L195) → `VehicleController.set_command`. В режиме `remote` мир обращается к адаптеру как владелец. Адаптер отсекает чужого владельца, модальный режим, неконечные значения и зажатые при передаче управления педали.

**Шаг Jolt.** Владелец порядка вычислений — [`_integrate_forces`](../../godot/vehicles/unbound/core/VehicleController.gd#L1154). Важны порядок чтения контактов и момент записи сил.

| Этап | Методы и участники | Где проверять изменения |
|---|---|---|
| 1. Сброс и состояние | `pending_reset`, `state.step`, локальные скорости, рыскание и угол скольжения | `integration/DrivingLabTest`, `physics/slow_switch` |
| 2. Руль и опора | [`_steer`](../../godot/vehicles/unbound/core/VehicleController.gd#L831) → `_suspension` → [Wheel.probe](../../godot/vehicles/unbound/core/Wheel.gd#L188), `_support`, `_arc`. Далее `_stability_wheel` | `physics/steering_response`, `physics/curbs`, `integration/VehicleAdapterTest` |
| 3. Передача и тяга | `_update_normal_corner_budget`, `_update_brake_stand`, [`_powertrain`](../../godot/vehicles/unbound/core/VehicleController.gd#L469), `_engine_braking`. Здесь связаны переключение, сцепление, ограничители и TCS | `physics/drivetrain`, `physics/clutch_response`, `physics/profile_shift` |
| 4. Тормоза и оси | `BrakeSystem.update`, `drift_entry`, [AxleAllocator.transfer](../../godot/vehicles/unbound/core/AxleAllocator.gd#L24), распределение запросов TCS и ESC по колёсам | `physics/axles`, `physics/drift_control`, `physics/handbrake_control` |
| 5. Шины и кузов | `AxleAllocator.integrate_pair` при выполнении условий, иначе `Wheel.tire`. Затем `_apply_contact`, сопротивление и прижимная сила | `physics/tire_flex`, `physics/TireModelTest`, `integration/VehicleCityRouteTest` |

Отдельный путь чтения состояния идёт через `write_dashboard` для экрана и `get_telemetry` для снимка. Не вводить вызовы UI, загрузку ресурсов или создание словарей на каждое колесо в физическом цикле.

### Где искать данные Томска

[TomskRoaded](../../godot/game/world/TomskRoaded.gd) наследует `TomskBuilt → TomskIsland → TomskFlat`. Базовый уровень обслуживает высоту и опору, следующие добавляют воду, здания и дороги. `World._physics_process` передаёт обе позиции в `prepare_focus`. [TomskT10T13Layers](../../godot/game/world/tomsk/TomskT10T13Layers.gd) подключает дополнительные слои через таблицу путей, проверяет `prepare_focus` и собирает `stats`. Имена с номерами этапов не исчерпывают актуальный состав слоёв.

[TomskRuntimeFlags.args](../../godot/game/world/tomsk/TomskRuntimeFlags.gd) кэширует аргументы. Явный флаг этапа может отключить набор по умолчанию, исключения перечислены в коде. T21 — интерфейс [Navigation](../../godot/game/ui/tomsk_navigation/Navigation.gd), T22 — `zone_at_xz` с флагом `--tomsk-t22-zones`, T23 — [запросы пешеходных данных](../../godot/game/world/tomsk/t23/TomskT23WalkFramework.gd), включая `nearest` и `connections`. Наличие T23 само по себе не означает автоматическое ведение персонажа по маршруту.

## Что остаётся связанным

В шести игровых скриптах по тысяче строк или больше. Среди них есть альтернативная физика RC12 и WetRoadRT со встроенным шейдером. Для следующего изменения полезнее смотреть на владельца состояния, чем на размер файла.

1. В [World](../../godot/game/World.gd) остаются 68 методов и 32 прямые ссылки на файлы. При выделении переключателя карт сначала зафиксировать, кто освобождает старые узлы, меняет опору и возвращает фокус ввода.
2. В Settings ещё связаны построение виджетов и применение параметров. Переносить их по категориям с проверкой отмены и повторного запуска. Зависимости между game и lab остаются двусторонними.
3. В физике следующий кандидат на разделение — `_steer`. Сохранить последовательность применения ограничителей и сравнить угол рейки на одинаковых командах. При смене профиля без помощи Drift контактные силы должны совпадать. Не переносить расчёт колёс в городской адаптер.

## Инварианты

- Jolt, фиксированные 60 Гц, один `RigidBody3D` на машину. Ввод не прикладывает сил. Ассисты и телеметрия не дублируют модель шин.
- Городские слои — статика 1, персонаж 2, тренировочные объекты 4, свободные предметы 8, транспорт 16, опора 32. Дороги, бордюры и рампы совмещают 1 и 32. Блокировка игрока 25, поиск уступа 1, лучи колёс 32. У отдельного стенда своя конфигурация пола. Не присваивать опору дверям и световым объёмам.
- [Требования к движению](../../godot/game/player/provenance/ANIMATION_REQUIREMENTS.md) и [условия переноса](../../godot/game/player/provenance/TRANSFER.md). Не изменять библиотеки, лицензии, исходные пути и идентификаторы ресурсов при разделении скриптов.
- В городе один WorldPresentation, один WorldEnvironment и одно солнце. Проверять доступность опций на конкретном устройстве. Адаптивное разрешение по умолчанию выключено.
- [SportSeatProfile](../../godot/game/interaction/SportSeatProfile.gd) требует явного `allow_unvalidated`. Вне галереи Hatch и Offroad управляются в режиме «Тест без посадки». На полигоне уже существует [StaticCabinProfile](../../godot/game/interaction/StaticCabinProfile.gd) с затемнением при переходе. Эти пути не подтверждают анимированную посадку в другие машины.

## Точность индекса

Статический анализ считает уникальные пары файлов по литералам существующих путей в Godot, включая часть конкатенаций с константой-каталогом. Он показывает первое совпадение. Код считывания тестом тоже даёт ссылку. Отдельные вызовы внутри одного класса GDScript определяются по имени. Сигналы, `Callable`, динамические `load`, обращения через `get_node`, переопределения и сформированные строки требуют проверки по исходнику. Для Python использован AST, для шейдеров, PowerShell и C++ — поиск типичных объявлений. Встроенный шейдер внутри строковой константы не анализируется как отдельный файл. Карта не доказывает отсутствие вызовов или достижимость всего найденного кода.
