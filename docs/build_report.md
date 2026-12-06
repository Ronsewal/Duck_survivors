# Android — отчеты сборки M0–M4

## M4 / W05 — Core Prototype

Собрано 6 декабря 2026 г.: `builds/battle_duck_core_debug.apk`, **28 737 051 байт** (27,41 MiB). SHA-256: `65D8B2E5D08026E281EE89112816B5807E61C8D3DC7791E486F0F314BBC121E1`.

Команда использует существующий `tools/build_android.ps1` с `-OutputPath builds/battle_duck_core_debug.apk` и путями из игнорируемого `.local/environment.json`. Godot 4.7.2.stable.steam.ed1daf0bf, Compatibility; Temurin JDK 17.0.13, существующие APK-шаблоны; экспортер выбрал установленные Build Tools 36.0.0-rc1. Системные установки и настройки не менялись.

Независимые проверки: apksigner 35.0.0 — подписи **v2/v3 verified**, один подписант; aapt — `com.example.battleduck`, versionName 0.0.1 / code 1, arm64-v8a, portrait, minSdk 24 / targetSdk 36. Разрешение INTERNET отсутствует. Проверка ZIP: сцены CoreLevel/CoreMap, последовательность и десять волн присутствуют; каталоги tests/tools/docs/addons исключены.

ПК: **1048 проверок, 0 ошибок**, контроль 1049/1 с exit 1, headless smoke и реальные клики/touch в 540×960/540×1200. Сборка содержит полный цикл Day/Night/Cleanup, базу, три механики способностей, десять волн и финального босса, результат и повтор. Debug-команды находятся в паузе. Это промежуточный Core Prototype с заглушками; редакторы M5 и финальная демо еще не готовы.

`adb devices -l` вернул пустой список. **Физическая установка, автономный запуск на POCO, сворачивание и реальные мобильные касания не проверены.** Q03 остается открытой; Gate G4 подтвержден на ПК со статически проверенным APK.

## M2 — бой и прогрессия

Собрано 6 декабря 2026 г.: `builds/battle_duck_m2_debug.apk`, 28 552 035 байт (около 27,23 MiB). SHA-256: `B199203DBDEDD415F9CE189112DB9A9E86C5DC8BBB0F80FC4C0C84C06F12D4A7`.

Apksigner 35.0.0: verified v2/v3, один подписант. Manifest: `com.example.battleduck`, версия 0.0.1 (1), arm64-v8a, portrait, экспортированный `GodotAppLauncher` alias с MAIN/LAUNCHER, разрешения INTERNET нет. В APK присутствуют Level Up/Pause и игровые ресурсы; каталоги tests/tools/docs/addons исключены. Команда существующего скрипта — с `-OutputPath builds/battle_duck_m2_debug.apk`; окружение M0 не менялось.

M2 содержит debug Sandbox, XP, три способности, пять слотов, Level Up и паузу. Физическая установка/запуск не проверены. Это промежуточная сборка; W05 требует полного цикла M4 и остается открытой.

## M1 — боевая тестовая сцена

Собрано 6 декабря 2026 г. существующим `tools/build_android.ps1` с `-OutputPath builds/battle_duck_m1_debug.apk`. Размер: 28 486 265 байт. SHA-256: `77E5C81CCB15743684DAF0F2382DF7C935193812A39D95AD24DD8ACBBCF0E33E`.

Независимая проверка установленным apksigner 35.0.0: подписи v2/v3 корректны, один подписант. Aapt: `com.example.battleduck`, versionName 0.0.1, versionCode 1, arm64-v8a; разрешений INTERNET нет. В ZIP присутствуют сцены карты и боя; каталогов `assets/tests`, `assets/tools`, `assets/docs`, `assets/addons` нет. Среда и экспортные пресеты те же, что в M0. Системные компоненты не устанавливались и не обновлялись.

APK содержит M1 Sandbox с debug-кнопками. Полные волны и экономика еще не реализованы; W05 не отмечается выполненной. Физическая установка и запуск на телефоне не проверены.

## M0 — историческая bootstrap-сборка

Дата: 6 декабря 2026 г. Конфигурация: debug, пакет для локальной проверки начального экрана. Игрового процесса пока нет.

| Поле | Фактический результат |
|---|---|
| APK | `builds/battle_duck_bootstrap_debug.apk` |
| Размер | 28 316 960 байт, около 27,01 MiB |
| SHA-256 | `856A839940E0D5B14A36047A46B12AB1D6A91A9E8CA3862CF60C3CC3E31E62D8` |
| Package ID | `com.example.battleduck`, подтвержден владельцем |
| Версия | versionName 0.0.1, versionCode 1 |
| Godot | 4.7.2.stable.steam.ed1daf0bf, standard |
| Рендерер | gl_compatibility |
| Архитектура | Только arm64-v8a |
| Ориентация | Portrait, подтверждена через AndroidManifest |
| SDK в APK | minSdk 24, targetSdk 36, compileSdk 36 из готового шаблона |
| Среда сборки | JDK 17.0.13; SDK с Platform 34; Godot выбрал установленные Build Tools 36.0.0-rc1; Gradle не используется |
| Шаблоны | Существующие android_debug.apk / android_release.apk Godot 4.7.2.stable |
| Подпись | Debug; независимый apksigner из Build Tools 35.0.0: verify OK, APK Signature Scheme v2/v3 |
| INTERNET | Разрешение отсутствует в manifest |
| Исключения | Каталогов разработки tests/tools/docs/addons в assets APK нет |
| Физическая установка | Не выполнялась: ADB не показывает подключенных устройств |
| Release | Пресет создан, ключ владельца не предоставлен, экспорт не проверен |

Использование установленного SDK с готовым шаблоном подтвердилось реальным экспортом; рекомендованные в документации версии SDK не устанавливались. Сведения о целевом SDK взяты из полученного APK, а не из предположений об установленной Platform 34. Предварительные Build Tools 36.0.0-rc1 — особенность текущего окружения; они зафиксированы для воспроизведения и не объявляются рекомендованной конфигурацией.

Полные журналы экспортера, apksigner, aapt и manifest находятся локально в `.tools/logs/`. Команды воспроизведения: `docs/setup_windows.md`. APK не проверен на POCO X3 Pro; утверждения о FPS, offline-запуске на устройстве и стабильности отсутствуют.
