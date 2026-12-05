# Battle Duck Survivors

Локальный проект Godot 4.7.2 standard (типизированный GDScript, Compatibility).
Реализованы M0 и C01–C02: тестовая карта, движение утки, камера, препятствия, HQ и слоты зданий. Боевая система еще не реализована.

Требования: [design.md](design.md). План и критерии: [tasks.md](tasks.md).
Актуальный прогресс: [docs/implementation_status.md](docs/implementation_status.md).
Предложения, требующие решения владельца: [docs/decisions.md](docs/decisions.md).

Откройте `project.godot` в Godot 4.7.2 standard и нажмите F5, затем «Открыть тестовую карту». Либо откройте `scenes/test_level.tscn` и нажмите F6. Движение — WASD/стрелки или перетаскивание по свободной области карты для аналогового джойстика. «Заново» сбрасывает карту, «Меню» возвращает на начальный экран. RU/EN переключается в меню, русский выбран по умолчанию.

Данные меняются в Inspector: `data/player/default_player.tres` (движение/ввод/графика), `data/levels/test_level.tres` (границы/камера/ссылки). Карту редактируйте в `scenes/maps/test_map.tscn`: Ground — TileMapLayer, Objects — HQ/слоты/скалы, PlayerSpawn — старт игрока, North/South/East/West — регионы спавна. Шаблоны и runtime-состояние разделены; будущие системы пока представлены только начальными схемами данных.

Проверки из PowerShell в корне проекта:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/run_tests.ps1 -VerifyFailurePath
```

Скрипт проверяет импорт, bootstrap-сцену, настройки и локализацию, затем проверяет ненулевой код намеренно падающего теста и обычный запуск. Ошибки Godot считаются провалом даже при коде выхода 0.

Подготовка переносимых инструментов, Android-экспорт и локальные переменные описаны в [docs/setup_windows.md](docs/setup_windows.md). `.tools/`, `.godot/`, `builds/` и секреты исключены из Git.

Структура: `scenes/` — сцены, `scripts/` — логика, `components/` — компоненты, `data/` — ресурсы контента, `ui/` — тема и локализация, `assets/` — будущие ассеты владельца, `addons/` — будущие инструменты геймдизайнера, `tests/` — проверки, `tools/` — скрипты разработки. Пустые каталоги сохранены через `.gitkeep`.

Переводы редактируются в `ui/localization/strings.csv`; Godot генерирует соседние `.translation`. Эти два небольших ресурса также входят в исходники, чтобы самый первый запуск не ссылался на отсутствующие переводы до импорта CSV.
