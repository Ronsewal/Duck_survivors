# Bootstrap Android — отчет сборки M0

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
