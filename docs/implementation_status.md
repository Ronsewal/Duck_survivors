# Статус реализации

Обновлено: 6 декабря 2026 г. Текущий результат — bootstrap M0, игровой процесс еще не реализован.

| ID | Статус | Реализация и доказательства | Ограничения / следующий шаг |
|---|---|---|---|
| D00 | done | `docs/decisions.md`: все категории §17 и предложения D00, статусы, связанные задачи и проверки; временный package ID явно принят владельцем | DEC01–DEC14 остаются proposed; не реализовывать затронутые правила до решения |
| D01 | done | `docs/setup_windows.md`: ОС, CPU/GPU/RAM, Git, PowerShell, Godot --version, JDK, SDK, шаблоны и ADB | Подключенных ADB-устройств нет; ОС телефона и драйвер не подтверждены |
| D02 | done | `project.godot`, `scenes/main.tscn`, `scripts/main.gd`, Input Map, Theme, RU/EN, структура, `.gitignore`, `tests/test_runner.gd`, `tools/run_tests.ps1` | 23 bootstrap-проверки, контроль намеренного провала с кодом 1; игровой логики нет |
| D03 | done | `export_presets.cfg`, `tools/prepare_local_tools.ps1`, `tools/build_android.ps1`; реальный debug APK, подпись и manifest проверены | Только bootstrap debug; release-подпись не предоставлена; физическая установка/запуск не проверены |
| C01–Q05 | todo | Реализация следующих этапов не начата | Следующий шаг — C01, затем C02; будущая физическая приемка Q03 зависит от телефона |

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
