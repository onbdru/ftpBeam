# TODO — План разработки FTP Beam

## Архитектурные решения
- **Независимые панели** (как в Transmit): любую панель можно переключить в Закладки / Локальная ФС / Удалённый сервер (включая сценарий Сервер ↔ Сервер).
- **TOFU-диалог проверки хостов:** при первом подключении к SFTP (SSH Host Key) или FTPS (самоподписанный / неизвестный TLS-сертификат) показывать fingerprint / информацию с выбором «Доверять и сохранить», «Доверять один раз» или «Отклонить».
- **WebDAV-синхронизация:** только вручную по кнопке (в тулбаре и в Настройках → Sync) с обязательным диалогом разрешения конфликтов (`Replace Local Data` / `Replace Server Data`).
- **Целевая конфигурация:** macOS 14.0+ (`arm64`), App Sandbox = Off, Bundle ID `com.ftpbeam.app`, готовая иконка `icon.icon` (Liquid Glass).
- **Структура проекта:** локальный Swift Package (`FTPBeamCore` + `CLibCurl` + `FTPBeamCoreTests`) + нативный Xcode-проект (`FTPBeam.xcodeproj`).

---

## Этап 1 — MVP протоколов (`FTPBeamCore` + `CLibCurl`)
- [x] Создать `Package.swift` (`Citadel`, `CLibCurl`, `FTPBeamCore`, `FTPBeamCoreTests`)
- [x] Реализовать C-обёртку `CLibCurl` (`CurlHelpers.h` / `CurlHelpers.c`)
- [x] Подтянуть `Citadel` (`swift package resolve`) и проверить его API
- [x] Создать модели (`ProtocolType`, `AuthMethod`, `Bookmark`, `ConnectionCredentials`, `FileItem`, `FileSystemError`) и `HostTrustStore` (TOFU)
- [x] Реализовать протокол `FileSystemProvider` (+ `RemoteCommandExecutable`) и `RemotePathUtilities`
- [x] Реализовать `LocalFileSystemProvider`
- [x] Реализовать `FTPListingParser` (MLSD + UNIX LIST) и `FTPProvider` (FTP / FTPS Explicit / FTPS Implicit + TOFU TLS)
- [x] Реализовать `SFTPProvider` (Citadel: пароль / SSH-ключ + TOFU Host Key + `executeCommand`)
- [x] Написать юнит-тесты (`FTPListingParserTests`, `LocalFileSystemProviderTests`, `HostTrustStoreTests`, `BookmarkAndPathTests`) и проверить `swift build` + `swift test`

## Этап 2 — UI, иконки, локальные файлы, закладки и локализация
- [x] Создать нативный Xcode-проект `FTPBeam.xcodeproj` (macOS 14+, `arm64`, App Sandbox = Off, линковка `FTPBeamCore`)
- [x] Подключить готовую иконку `icon.icon` (Icon Composer / Liquid Glass)
- [x] Создать `Localizable.xcstrings` (`en` по умолчанию + `ru`)
- [x] Реализовать `KeychainStore` (хранение паролей/passphrase по UUID закладки) и `BookmarkStore` (локальное хранение + Export/Import JSON без паролей)
- [x] Сверстать однооконный интерфейс (`HSplitView`) с двумя независимыми панелями (Закладки / Локальная ФС / Сервер), табличным видом, системными цветами и иконками (`NSWorkspace.shared.icon(forFileType:)` + SF Symbols с `.symbolEffect`)
- [x] Реализовать быстрый поиск/фильтр (`Cmd + F`), скрытые файлы (`Cmd + Shift + .`, по умолчанию включены), диалог TOFU, CRUD-операции (создание папки, переименование, удаление, копирование пути) и все горячие клавиши (`Cmd + R`, `Cmd + Shift + N`, `Cmd + Shift + .`, `Cmd + I`, `Cmd + Option + C`, `Cmd + F`, `Cmd + Backspace`, `Enter`)
- [x] Проверить сборку `xcodebuild`

## Этап 3 — Очередь передачи, конфликты и Drag & Drop
- [x] Реализовать `TransferQueue` (активные/ожидающие задачи, прогресс, скорость MB/s, ETA, отмена отдельных задач и Stop All)
- [x] Компактный индикатор в тулбаре (`.symbolEffect(.pulse)`) + раскрывающийся Popover
- [x] Модальное окно конфликтов файлов (`Overwrite`, `Skip`, `Rename` + `Apply to All`)
- [x] Drag & Drop между панелями (включая группы файлов и Сервер ↔ Сервер через временный буфер) и напрямую из Finder / Рабочего стола
- [x] Проверить сборку и юнит-тесты очереди/конфликтов

## Этап 4 — Расширенные фичи, настройки и WebDAV-синхронизация
- [x] Окно Get Info / CHMOD (`Cmd + I`, числовой код + чекбоксы + `Apply recursively` для Local / SFTP `chmod -R` / FTP `SITE CHMOD`)
- [x] Редактирование удалённых файлов во внешнем редакторе (`/tmp/...` + `DispatchSource` автозагрузка при сохранении)
- [x] Работа с архивами (`Compress to ZIP` и `Extract` локально через `/usr/bin/zip`/`unzip` и на SFTP-сервере через SSH)
- [x] Окно настроек macOS (`Cmd + ,`): вкладки `General` (порядок панелей, стартовая папка, скрытые файлы, язык), `Editors` (редактор по умолчанию, автозагрузка), `Transfers` (конфликты файлов/папок, одновременные передачи, звук завершения, автоочистка), `Sync` (WebDAV + Test Connection + Sync Now + Export/Import JSON)
- [x] Реализовать `WebDAVSyncService` (`URLSession`: `PROPFIND`, `MKCOL`, `GET`, `PUT`) с ручным запуском и диалогом разрешения конфликтов (`Replace Local Data` / `Replace Server Data`)
- [x] Проверить сборку и юнит-тесты

## Этап 5 — Релиз и CI/CD
- [ ] Настроить GitHub Actions (`.github/workflows/release.yml`) для сборки `arm64` `.app` и упаковки `.dmg` в GitHub Releases
- [ ] Дополнить `README.md` инструкцией по первому запуску и обходу Gatekeeper (`xattr -cr` / Настройки → Конфиденциальность)
- [ ] Финальная проверка сборки и всех тестов
