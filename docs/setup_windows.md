# Окружение Windows и сборка

Проверено 6 декабря 2026 г. Системные компоненты не устанавливались и не обновлялись.

## Инвентаризация D01

| Компонент | Фактический результат |
|---|---|
| ОС | Windows 11 Home, 10.0.26200, x64 |
| CPU | Intel Core i7-13700HX |
| GPU | NVIDIA GeForce RTX 4060 Laptop GPU |
| RAM | 16 886 128 640 байт, около 15,73 GiB |
| PowerShell | 5.1.26100.9818 |
| Git | 2.56.1.windows.1; локальный репозиторий при старте отсутствовал |
| Godot | 4.7.2.stable.steam.ed1daf0bf, standard, установлен в Steam |
| Java | Temurin OpenJDK 17.0.13+11 |
| ADB | 1.0.41, platform-tools 35.0.2-12147458 |
| Android SDK | `%LOCALAPPDATA%/Android/Sdk`; platform android-34 |
| Build Tools | 34.0.0, 35.0.0, 36.0.0-rc1 |
| Command-line Tools | Каталог latest найден; точная версия отдельно не проверялась |
| NDK | 28.0.12674087 |
| CMake | В том числе 3.10.2.4988404 |
| Шаблоны | Android debug/release 4.7.2.stable в Steam `editor_data/export_templates` |
| Телефон | `adb devices -l` вернул пустой список; модель, Android, драйвер и запуск на телефоне не подтверждены |

Полные локальные пути сохраняются только в игнорируемых `.local/` и `.tools/`. Обнаруженное окружение отличается от рекомендованного Android SDK ниже; результат реального экспорта фиксируется отдельно, без объявления этих версий достаточными заранее.

Версия движка подтверждена командой `--version` и [официальным архивом 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/). Другую версию не подставлять автоматически.

По [документации Android-экспорта Godot 4.7](https://docs.godotengine.org/en/4.7/tutorials/export/exporting_for_android.html) рекомендованы JDK 17, platform-tools 35+, Build Tools 35.0.1, Platform 35, CMake 3.10.2.4988404 и NDK 28.1.13356709. Gradle-сборка в bootstrap отключена; используются готовые APK-шаблоны. Недостающие пакеты SDK нельзя считать установленными.

## Переносимые инструменты

Передайте путь к уже установленному standard Godot 4.7.2:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/prepare_local_tools.ps1 -SourceGodotPath '<путь к Godot.exe>' -TemplateDirectory '<каталог 4.7.2.stable>'
```

Если шаблоны лежат рядом с движком в `editor_data` либо в `%APPDATA%/Godot`, последний параметр можно опустить. Скрипт копирует только движок, при наличии Steam DLL и два Android APK-шаблона в `.tools/godot`. Маркер `._sc_` включает переносимые настройки редактора. Новых загрузок/установок нет. Повторный запуск обновляет только эту рабочую копию.

`GODOT_PATH` или `-GodotPath` поддерживаются тестовым и сборочным скриптом. Для Android требуется именно переносимая копия `.tools/godot/godot.exe`: сборочный скрипт заново создает ее служебный файл настроек и не меняет общий редактор.

## Проверки

```powershell
git --version
java -version
& ./.tools/godot/godot.exe --headless --version
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_tests.ps1 -VerifyFailurePath
```

Логи лежат в `.tools/logs`. Exit code 0 означает успех скрипта, 1 — провал. Неподходящая версия движка отклоняется. `-VerifyFailurePath` ожидает код 1 только у отдельного намеренно падающего прогона; сам скрипт возвращает 0 при успешной проверке этого поведения.

Флаги `-ExecutionPolicy Bypass` применяются только к дочернему процессу; системная политика PowerShell не меняется. При ограничении Codex на чтение SDK/сертификатов может понадобиться разрешенный запуск за пределами файловой песочницы; это отличается от ошибки проекта.

## Android

После согласования временного package ID в DEC18:

```powershell
$env:ANDROID_HOME = Join-Path $env:LOCALAPPDATA 'Android/Sdk'
$env:JAVA_HOME = '<каталог JDK 17>'
powershell -NoProfile -ExecutionPolicy Bypass -File tools/build_android.ps1
```

Также поддерживаются `-AndroidSdkPath`, `-JavaSdkPath`, `-GodotPath`, `-OutputPath` и `ANDROID_SDK_ROOT`. Скрипт проверяет инструменты, запускает импорт и экспорт, требует новый непустой APK и выводит SHA-256. Результат по умолчанию: `builds/battle_duck_bootstrap_debug.apk`, arm64. Интернет-разрешение отключено.

Обнаруженные пути на этом компьютере также сохранены в игнорируемом `.local/environment.json`. Для повторного экспорта без ручного ввода путей:

```powershell
$localTools = Get-Content .local/environment.json -Raw | ConvertFrom-Json
powershell -NoProfile -ExecutionPolicy Bypass -File tools/build_android.ps1 -GodotPath $localTools.GodotPath -AndroidSdkPath $localTools.AndroidSdkPath -JavaSdkPath $localTools.JavaSdkPath
```

Опция `-CheckEnvironmentOnly` выполняет проверку инструментов и импорт без экспорта APK. Готовый пакет дополнительно проверен `apksigner verify --verbose --print-certs`, `aapt dump badging` и `aapt dump xmltree ... AndroidManifest.xml`; результаты приведены в `build_report.md`.

Для обычного пресета `-Configuration Release` требуются локальные переменные `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `GODOT_ANDROID_KEYSTORE_RELEASE_USER`, `GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD`. Это официальные переменные Godot; значения не записываются в исходники. Ключ подписи создает и хранит владелец. Наличие пресета не означает, что release-сборка проверена.

При подключении телефона с разрешенной USB-отладкой:

```powershell
& "$env:ANDROID_HOME/platform-tools/adb.exe" devices -l
& "$env:ANDROID_HOME/platform-tools/adb.exe" install -r builds/battle_duck_bootstrap_debug.apk
& "$env:ANDROID_HOME/platform-tools/adb.exe" shell monkey -p com.example.battleduck -c android.intent.category.LAUNCHER 1
```

Установку выполнять после подтверждения устройства и package ID. Не удалять существующее приложение для обхода конфликта подписи без решения владельца. На телефоне проверить запуск без сети, портретную ориентацию, RU/EN и системную кнопку «Назад». Проверки игрового управления и сессии будут возможны после реализации игры.

Если понадобится обновление SDK, сначала явно согласовать изменение окружения. Команда из официальной инструкции, **пока не выполнена**:

```powershell
sdkmanager --sdk_root='<SDK>' 'platform-tools' 'build-tools;35.0.1' 'platforms;android-35' 'cmdline-tools;latest' 'cmake;3.10.2.4988404' 'ndk;28.1.13356709'
```
