---
trigger: always_on
description: Mandatory UI review against macos-design-skill whenever creating or modifying interface components in FTP Beam.
---

# Правило проверки UI по `macos-design-skill`

При создании или изменении **любых UI-компонентов, экранов, диалогов, меню, тулбаров или деталей интерфейса** в проекте FTP Beam обязательно сверяй результат со скилом `macos-design` ([SKILL.md](.agents/skills/macos-design-skill/SKILL.md) и файлы в `.agents/skills/macos-design-skill/references/`).

## Обязательный чеклист перед завершением UI-изменений

1. **Прочитай референсы скила** (если ещё не загружены в текущем диалоге):
   - `.agents/skills/macos-design-skill/references/layout-and-composition.md`
   - `.agents/skills/macos-design-skill/references/interaction-patterns.md`
   - `.agents/skills/macos-design-skill/references/visual-design.md`
2. **Цвета и Light/Dark Mode:** используй только системные цвета и материалы macOS (`Color.primary`, `Color.secondary`, `Color.accentColor`, `textBackgroundColor`, `windowBackgroundColor`, `.ultraThinMaterial`). Никакой ручной инверсии или захардкоженных палитр.
3. **Иерархия и хром:** разделяй зоны через фоны и тонкие разделители (`Divider`), без грубых рамок; размытие используй только на шапках, тулбарах и плавающих панелях (основной контент — непрозрачный).
4. **Progressive Disclosure и пустые состояния:** скрывай ненужные в текущем контексте контролы; для пустых списков и поиска используй `ContentUnavailableView`.
5. **Обратная связь и микроанимации:** все изменения состояний (поиск, drop-зона, копирование/сохранение, загрузка) должны иметь визуальный отклик (`.animation`, `.symbolEffect`, Toast, пунктирная рамка для drop-зоны).
6. **Горячие клавиши и подсказки:** у основных действий есть стандартный шорткат, подсказка в `.help(...)` с указанием клавиш и запись в шпаргалке `ShortcutsSheet`.
7. **Drag & Drop и локализация:** поддерживай нативное перетягивание (внутри и из Finder) и добавляй все новые строки в `FTPBeam/Resources/Localizable.xcstrings` для `en` и `ru`.
