# Статус реализации

Обновлено: 6 декабря 2026 г. Выполнены M0 и M1 (C01–C07). На ПК доступна боевая тестовая сцена: карта, движение, HQ, четыре архетипа врагов, навигация, автоматическая стрельба и Ghost. Следующий этап — M2.

| ID | Статус | Реализация и доказательства | Ограничения / следующий шаг |
|---|---|---|---|
| D00 | done | `docs/decisions.md`: журнал решений; DEC02–DEC03, DEC07–DEC08, DEC10 и снимок снаряда из DEC09 приняты владельцем | Остальные proposed согласуются перед затронутой системой |
| D01 | done | `docs/setup_windows.md`: ОС, CPU/GPU/RAM, Git, PowerShell, Godot --version, JDK, SDK, шаблоны и ADB | Подключенных ADB-устройств нет; ОС телефона и драйвер не подтверждены |
| D02 | done | `project.godot`, `scenes/main.tscn`, `scripts/main.gd`, Input Map, Theme, RU/EN, структура, `.gitignore`, `tests/test_runner.gd`, `tools/run_tests.ps1` | 23 bootstrap-проверки, контроль намеренного провала с кодом 1; игровой логики нет |
| D03 | done | `export_presets.cfg`, `tools/prepare_local_tools.ps1`, `tools/build_android.ps1`; реальный debug APK, подпись и manifest проверены | Только bootstrap debug; release-подпись не предоставлена; физическая установка/запуск не проверены |
| C01 | done | `data/types/`, внешние `.tres`, `scripts/data_catalog.gd`, `scripts/runtime/entity_state.gd`; валидация ID/ссылок/диапазонов, round-trip, независимость HP/уровней/коллекций | Поля вводятся постепенно по плану; схема не означает реализацию будущих систем |
| C02 | done | `scenes/maps/test_map.tscn`, `scenes/player.tscn`, `scenes/test_level.tscn`, управление и камера; TileMapLayer 40×40, HQ, 4 слота, скалы, границы, 4 группы спавна; запуск из меню | PC: клавиатура, аналоговая эмуляция мышью, две портретные пропорции; физический touch на телефоне не проверен |
| C03 | done | `components/health_component.gd`, `hitbox_component.gd`, `scripts/combat/stat_block.gd`, `damage_event.gd`, `data/combat/default_limits.tres`; броня/крит/уклонение/отбрасывание, источники модификаторов, HP и события уничтожения HQ | Полные статусы и перки — следующие этапы |
| C04 | done | `target_registry.gd`, `world_navigation.gd`, `enemy_controller.gd`; два радиуса, якорь и гистерезис, AStarGrid2D, общий кэш, динамические препятствия, soft separation, летающие | Параметры навигации/AI редактируются; нагрузка на 200 врагов пока не измерена |
| C05 | done | Walker/Runner/Tank/Shooter `.tres`, `components/enemy_attack.gd`, общие снаряды; melee/ranged с windup/recovery/cooldown, LOS, отдельный контактный урон только игроку | Остальные типы атак и босс — X01/W03 |
| C06 | done | Alive/Ghost, таймер 5 игровых секунд, маски коллизий и хитбокса, запреты урона/агро/подбора, поиск безопасной точки с бюджетом запросов, полное HP и 1 сек. защиты; поражение HQ в Ghost | Интеграция с настоящим подбором, аурами и границей Day — P01/P02/W01; интерфейсы подготовлены |
| C07 | done | `components/auto_weapon.gd`, `scripts/combat/projectile.gd`, M1 Sandbox: четыре кнопки спавна, смерть/Ghost, бессмертие, пути/HP/коллизии, счетчики, рестарт | Полные волны, XP, экономика и строительство не реализованы; это не Gate G4 |
| P01–Q05 | todo | Следующий этап — M2: XP, способности, Level Up и единая пауза | DEC11/DEC12 приняты владельцем; физическая приемка Q03 зависит от телефона |

## Проверка M1 / Gate G1

- `tools/run_tests.ps1 -VerifyFailurePath`: 159 проверок, 0 ошибок; дополнительный контролируемый прогон — 160 проверок, ровно один намеренный провал, код 1.
- Тесты разделены на данные/карту, общие статы и урон, AI/навигацию, атаки врагов, Ghost и автоматическое оружие. Используется настоящий PhysicsServer2D: коллизии, LOS, swept projectile, пробитие, дружественные здания, восстановление среди врагов.
- `tools/capture_core.gd -Rendered`: меню → карта → меню, GUI/джойстик, RU/EN, спавн четырех архетипов, стрельба, Ghost и поражение. Размеры 540×960 и 540×1200; OpenGL 3.3 Compatibility, RTX 4060. Скриншоты `.tools/outpost_*_{combat,ghost,defeat}.png`.
- Игровые параметры находятся в `.tres`; временная графика собственная, SVG/процедурные фигуры. В обычной сборке кнопки debug скрыты и команды не выполняются.
- Чистая копия 184 исходных файлов в `.tools/clean-m1` без кэша: импорт, 159 проверок, контроль намеренного провала и запуск прошли. Журналы — `.tools/clean-m1/.tools/logs`.
- Дополнительно собран `builds/battle_duck_m1_debug.apk`, 28 486 265 байт, SHA-256 `77E5C81CCB15743684DAF0F2382DF7C935193812A39D95AD24DD8ACBBCF0E33E`. Независимый apksigner: v2/v3 verified; aapt: `com.example.battleduck`, arm64-v8a, разрешения INTERNET нет; ZIP не содержит каталогов разработки. Установка на телефоне не проверена. Это тестовый M1 APK, не первый полный Core Prototype из W05.

## Проверка C01–C02

- `tools/run_tests.ps1 -VerifyFailurePath`: 69 проверок без ошибок; ресурсный round-trip, независимость состояния, ввод, геометрия и камера. Контрольный прогон: 70 проверок, ровно один намеренный провал, код 1.
- `tools/run_godot_script.ps1 -Script res://tools/capture_core.gd -Rendered -Resolution 540x960` и `540x1200`: реальные переходы меню → карта → меню, GUI не запускает джойстик, мышь включает аналоговый ввод, отпускание над HUD сбрасывает ввод. Проверено OpenGL 3.3 Compatibility на RTX 4060.
- Скриншоты `.tools/outpost_*_{menu,ru,en,joystick}.png` просмотрены; RU/EN и HUD помещаются в обоих размерах.
- Начальный ограниченный запуск тестов не имел доступа к сертификатам и `user://`; разрешенный запуск Godot вне песочницы прошел. Системные настройки не менялись.
- Тестовый контент — исходные редактируемые `.tres` и `.tscn`; обычная игра их не генерирует и не перезаписывает. Одноразовая утилита `tools/create_test_content.gd` по умолчанию отказывается заменять существующие ресурсы.

## Выполненные команды

Полные локальные пути не входят в исходники; параметры задаются аргументами/переменными окружения, см. `setup_windows.md`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/prepare_local_tools.ps1 -SourceGodotPath '<установленный Godot 4.7.2>'
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_tests.ps1 -VerifyFailurePath
powershell -NoProfile -ExecutionPolicy Bypass -File tools/build_android.ps1 -AndroidSdkPath '<SDK>' -JavaSdkPath '<JDK 17>'
```

Тестовый запуск завершился кодом 0; 23 проверки без ошибок. Отдельный intentional failure: 24 проверки, ровно 1 намеренный провал, код 1. Обычный headless-запуск главной сцены завершился без ошибок. Видимый запуск через OpenGL 3.3 Compatibility на RTX 4060 проверен по снимку `.tools/bootstrap.png`: русский текст и кнопки помещаются в окно 540×960.

Чистый импорт повторен на отдельной копии 51 сохраняемого исходного файла в `.tools/clean-source` без `.godot/`: импорт, все 23 проверки, intentional failure и запуск прошли с ожидаемыми кодами. Подготовительный PowerShell-скрипт также выполнен успешно. Подробная матрица проверок M0 — `docs/test_report.md`.

APK: `builds/battle_duck_bootstrap_debug.apk`, 28 316 960 байт; SHA-256 `856A839940E0D5B14A36047A46B12AB1D6A91A9E8CA3862CF60C3CC3E31E62D8`. Независимая проверка `apksigner verify` подтвердила подписи v2/v3. Проверка `aapt` подтвердила `com.example.battleduck`, версию 0.0.1 (1), arm64, portrait; разрешение INTERNET отсутствует. Каталогов разработки `assets/tests`, `assets/tools`, `assets/docs`, `assets/addons` в APK нет. См. `build_report.md`.

В ходе проверки исправлены коды стрелок в Input Map, включен требуемый Android-экспортером ETC2/ASTC и добавлена обязательная временная иконка. Скрипты отклоняют сообщения ERROR даже при нулевом коде Godot; неуспешный экспорт не выдается за готовую сборку. Прежние рабочие APK сохраняются до успешного нового экспорта.

## Контрольный результат G0

Запуск на ПК, тестовый контур и bootstrap APK подтверждены. Физическая проверка установки и запуска остается внешней незавершенной проверкой: `adb devices -l` пуст. Это не блокирует C01–C02, но не позволяет заявить мобильную работоспособность или закрыть будущий Q03.

Системные инструменты не устанавливались/обновлялись. Настройки Android-экспорта созданы только в переносимой копии `.tools/godot`; общие настройки Steam Godot не менялись. Сетевых компонентов в runtime нет. Удаленный репозиторий и публикация не настроены.
