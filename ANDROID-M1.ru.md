# Локальная сборка Riverside для Android

В PowerShell 7 из корня проекта запустите нужный вариант.

```powershell
# Полная M1 после восстановления шести файлов по README
./build-android-m1.ps1 -CheckOnly
./build-android-m1.ps1

# Самостоятельный автомобильный просмотр без персонажа
./build-android-m1.ps1 -CityPreview -CheckOnly
./build-android-m1.ps1 -CityPreview
```

Для Godot 4.8 stable скрипт ищет Windows-редактор и консольный запускатель в `build/engine48/`, а шаблон `android_debug.apk` в `build/engine48/templates/`. Параметры `-Godot` (полный путь к `*_console.exe`), `-Templates`, `-Sdk` и `-Jdk` задают другие пути. По умолчанию используются Android SDK из `$HOME/AppData/Local/Android/Sdk`, новейшие установленные стабильные Build Tools с поддержкой `zipalign -P 16` и JDK из `JAVA_HOME`.

Проверка `-CheckOnly` сверяет входные файлы и версию движка. Сборка создаёт временную копию проекта и отдельный профиль, выполняет чистый импорт, тесты и экспорт. В обоих вариантах запускается DrivingLabTest. Для M1 добавляются проверка библиотек, тест персонажа и WorldIntegrationTest. Для автомобильного просмотра выполняется CityPreviewTest. Результаты проверок смотрите в `build/UNBOUND-M1-preview-logs/` или `build/UNBOUND-City-preview-logs/`.

| Сцена | Пакет | Проверенный выходной файл |
|---|---|---|
| World | `org.teamds.unbound.m1preview` | `build/UNBOUND-M1-preview.apk` |
| CityPreview | `org.teamds.unbound.citypreview` | `build/UNBOUND-City-preview.apk` |

Каждый запуск создаёт новый одноразовый тестовый ключ. Android не примет такую сборку как обновление предыдущей с другой подписью. Скрипт проверяет подпись, выравнивание, имя пакета, ABI и ресурсы, затем копирует APK и печатает SHA-256. При ошибке в каталоге может остаться результат предыдущего запуска. Скрипт ничего не устанавливает и не публикует. Проверка на телефоне проводится отдельно.
