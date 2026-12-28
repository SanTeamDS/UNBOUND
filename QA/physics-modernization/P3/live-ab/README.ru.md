# UNBOUND — continuous game-only REC telemetry

**Активная сессия ПК:** отдельный QA проект `C:\Users\isaev\AppData\Local\Temp\UNBOUND-Physics-AB-Live-20261229-004940-836576\godot`.
PID 4032, окно UNBOUND Physics QA (DEBUG), HWND 8720508 на момент запуска. Прежний PID31108 закрыт после явного подтверждения, все старые CSV и metadata скопированы в `../live-capture/legacy-final-20261229-005240`. Не раскрывать blind A/B до решения пользователя и не модифицировать активную игру.

Активный каталог данных указан в `LIVE_RECEIPT.json`, профиль остался прежним QA-only:
`C:\Users\isaev\AppData\Local\Temp\UNBOUND-Physics-AB-Desktop-20261229-003109-956434\player-profile\APPDATA\Godot\app_userdata\UNBOUND Physics QA\physics_live\20261229005242-761274266`.
Не удалять профиль или временный проект, пока идёт игра. Рабочий Git чист.

## Как пользоваться

- Играть как обычно. Непрерывная запись автоматически стартует даже без выбранной A/B пары. Переключение Normal/Drift и настройки пишутся автоматически.
- `REC ●` в панели HUD — индикатор записи. Нажатие или клавиша **F8** — отметка интересного момента, например просадка газа, тяжёлый поворот, занос; записывается только игровая отметка (время/режим/такт).
- QA A/B остаётся прежней: остановка, новая сцена/тот же автомобиль, случайная скрытая метка A/B. После перезапуска прежняя пара завершена; новая начинается при явном выборе A/B. Флаги actual записываются локально, но не раскрываются в пользовательском интерфейсе до его выбора Reveal.
- Не записываются общий клавиатурный ввод, тексты, экран, другие приложения, другие файлы. Только семантические игровые оси/педали/ручник, игра и физические данные машины.

## Что пишется

60 физ. отсчётов/с, 310 float32 полей = 1240 байт на ряд (~4,46 МБ/мин). Буфер максимум 240 рядов (~298 КБ) и запись батчем примерно раз/с вне интегратора, сегменты примерно 10 800 рядов / 3 мин. Непрерывно, старые сегменты не удаляются, нет 5‑минутного лимита; при ошибке записи или <512 МБ свободного места REC показывает ! и фиксирует drop/failure. Паузы/перезагрузки видны по physics tick и scene_seq. Никаких изменений solver, torque или input logic: только информационные значения в текущих функциях, точные intermediate local values не пересчитываются задним числом.

Формат little-endian float32, schema.json строго перечисляет порядок полей, NaN = стадия не вычислялась (не ноль). Основные группы:
- world x/y/z (метры, map_id=0 фиксированный исходный мир DrivingLab), spawn origin, course flag, forward xyz, nose heading rad, quaternion x/y/z/w, Euler x/y/z, world velocity и angular velocity xyz, направление движения; signed local lateral/forward speed, slip angle beta, yaw/pitch/roll rate, reset/teleport marker. Можно восстановить траекторию и отдельно направление корпуса/движения.
- фактический model, drive_mode (0 Comfort, 1 Sport, 2 Drift, 3 Normal), weather, camera, label, factor, trial, масса/загрузка и распределение.
- семантические requested in-game digital/touch/analog, deadzone, speed blend, source mask, actual sent steer, gas/brake/hand, neutral gate; input_tick указывает когда команда считана (может предшествовать интеграции на один такт).
- steering lock, падение лимита по скорости, grip reserve/scrub/transfer, counter/caster, raw/final rack target, response/rate, реальный rack угол, ассист strength/choice/enabled.
- request, engine demand, RPM, gear/ratio, shaft output, clutch proxy RPM, after-antistall/rev/launch/ESC/TCS, launch_limit, actual ESC cut, TCS capacity, engine drag, clutch shift ramps, окончательный момент, front/rear split, diff torques; истинные поля, а не оценка.
- колесные Fx/Fy, load (Fz), limit/grip use, slip/alpha, longitudinal/lateral speed, angular RPM/radius, angle, actual axle torque, requested brake и ABS activity, отдельно базовое/TCS/ESC торможение, surface/mu/hydro, температура/давление/износ.
- events.jsonl: session/part open/close, изменения игровых настроек, сцена, marker, drop/error/end.

## Проверка и анализ

Native smoke 179 подряд отсчётов (2..180), 179 unique rows, 0 drops, 0 errors. Native synthetic actual W+D in Normal probe: 255 samples, машина двигалась (speed 8,672 m/s), метка создана, exit 0. На реальном GUI после запуска файл part_0001 вырос до 1317 полных отсчётов; камера/позиция и силы присутствуют.

`decode_live.py <путь к сессии> --csv <новый.csv>`: читает ограниченную длину каждого файла на момент открытия, только полные записи; по умолчанию скрывает фактические флаги P1/P3 для сохранения blind. Без --csv выдаёт количество отсчётов/сегментов. Не добавлять --reveal-variant до разрешения. Полный row_schema в самой сессии.

Для безопасного анализа активной игры использовать только bounded read-only snapshots, новые отдельные папки QA, не читать хвост, дописываемый после начала snapshot. После завершения закрыть программу корректно, сохранить все части и events, проверить количество drops/session_end и SHA.
