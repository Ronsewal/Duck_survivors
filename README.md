# Battle Duck Survivors

Локальный проект Godot 4.7.2 standard (типизированный GDScript, Compatibility).
Сейчас реализован начальный экран этапа M0. Игровые механики еще не реализованы.

Требования: [design.md](design.md). План и критерии: [tasks.md](tasks.md).
Актуальный прогресс: [docs/implementation_status.md](docs/implementation_status.md).
Предложения, требующие решения владельца: [docs/decisions.md](docs/decisions.md).

Откройте `project.godot` в Godot 4.7.2 standard и нажмите F6 для открытой сцены либо F5 для проекта. Начальный экран позволяет переключить RU/EN; русский выбран по умолчанию. Input Map содержит WASD и стрелки; управление персонажем появится в C02.

Проверки из PowerShell в корне проекта:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_tests.ps1 -VerifyFailurePath
```

Скрипт проверяет импорт, bootstrap-сцену, настройки и локализацию, затем проверяет ненулевой код намеренно падающего теста и обычный запуск. Ошибки Godot считаются провалом даже при коде выхода 0.

Подготовка переносимых инструментов, Android-экспорт и локальные переменные описаны в [docs/setup_windows.md](docs/setup_windows.md). `.tools/`, `.godot/`, `builds/` и секреты исключены из Git.

Структура: `scenes/` — сцены, `scripts/` — логика, `components/` — компоненты, `data/` — ресурсы контента, `ui/` — тема и локализация, `assets/` — будущие ассеты владельца, `addons/` — будущие инструменты геймдизайнера, `tests/` — проверки, `tools/` — скрипты разработки. Пустые каталоги сохранены через `.gitkeep`.

Переводы редактируются в `ui/localization/strings.csv`; Godot генерирует соседние `.translation`. Эти два небольших ресурса также входят в исходники, чтобы самый первый запуск не ссылался на отсутствующие переводы до импорта CSV.
