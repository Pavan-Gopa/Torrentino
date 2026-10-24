# Torrentino — Work Package Cards

> Condensed cards for agent execution. Full details: `TORRENTINO_NATIVE_MACOS_IMPLEMENTATION_PLAN.md`.

---

## WP-00 — Recovery checkpoint и чистая рабочая ветка

**Track:** FOUNDATION
**Goal:** Гарантировать откат до текущего состояния.

**Target files:** `.gitignore`, `AI_Workflow_Kit/docs/AI/STATE.yaml`

**Tasks:**
1. Зафиксировать `git status`, commit и diff
2. Создать commit текущего dirty state без исправлений
3. Создать `backup/pre-native-macos-<timestamp>` tag
4. Добавить/создать GitHub remote (с участием владельца)
5. Push commit + backup tag/branch
6. Создать `codex/native-macos` branch
7. Записать failing `cargo check` как baseline evidence

**Gate:**
- [ ] Checkpoint доступен локально и на GitHub
- [ ] Dirty user work сохранён
- [ ] Recovery checkout проверен read-only
- [ ] Legacy failure честно документирован

**Запрещено:** исправлять Tauri-код, очищать target, начинать Native до off-site backup.

---

## WP-01 — libtorrent arm64 bakeoff

**Track:** FOUNDATION
**Goal:** Доказать выбранный engine до UI.

**Target files:** `Native/ThirdParty/`, `Native/TorrentinoEngineBridge/` (harness)

**Tasks:**
1. Выбрать stable libtorrent 2.x, зафиксировать tag/commit/SHA
2. Зафиксировать Boost/TLS dependencies
3. Собрать minimal headless arm64 harness
4. Проверить: add .torrent, magnet metadata, pause/resume, v1/v2/hybrid IDs, save/load resume, session state, clean shutdown, crash restore, torrent creation
5. Запустить initial 24h soak
6. ASan/UBSan
7. Проверить `file`, `lipo`, `otool -L`, rpaths, minOS
8. Сохранить license/SBOM draft

**Gate:**
- [ ] Restore без потери registry/partial data
- [ ] Нет Homebrew runtime links
- [ ] Точный dependency lock
- [ ] Все C++ exceptions остаются внутри harness
- [ ] 24h без crash/hang

---

## WP-02 — Signed SMAppService lifecycle spike

**Track:** FOUNDATION
**Goal:** Доказать process model.

**Target files:** `Native/TorrentinoApp/` (minimal), `Native/TorrentinoEngineAgent/` (minimal), `Native/Config/`

**Tasks:**
1. Создать минимальные Swift app + agent
2. Зарегистрировать agent через SMAppService
3. Поднять signed Mach XPC
4. Сделать hello/health/durable counter
5. Проверить: close UI, SIGKILL UI, reopen, SIGKILL agent, launchd restart, logout/login, reboot, denied/requiresApproval, update N-1→N
6. Зафиксировать plist/identity/lifecycle contract
7. Проверить update state machine §8.6
8. Повторить в Developer ID configuration и clean user

**Gate:**
- [ ] UI/agent lifecycle доказан на подписанной сборке
- [ ] Agent не требует root
- [ ] Нет второго экземпляра
- [ ] Reconnect возвращает authoritative state
- [ ] Helper корректно unregister-ится
- [ ] Denial не включает in-process fallback
- [ ] N-1/N/downgrade semantics доказаны

---

## WP-03 — Native project skeleton и strict concurrency

**Track:** FOUNDATION
**Goal:** Создать поддерживаемый native foundation.

**Target files:** `Native/Torrentino.xcodeproj`, `Native/Config/`, `Native/TorrentinoApp/`, `Native/TorrentinoDomain/`, `Native/TorrentinoIPC/`

**Tasks:**
- Xcode targets/modules из §5 плана
- macOS 13/arm64 settings
- Swift 6 strict concurrency complete
- Warnings as errors для CI
- String Catalog English/Russian
- Basic app shell, menu, Settings placeholder
- Test profiles не используют production Application Support
- Debug/Release xcconfig

**Gate:**
- [ ] Clean build без warnings
- [ ] Unit test target запускается
- [ ] App показывает native empty state
- [ ] Старая версия не затронута

---

## WP-04 — Bridge и engine kernel

**Track:** ENGINE
**Goal:** Безопасно подключить libtorrent к agent.

**Target files:** `Native/TorrentinoEngineBridge/`, `Native/TorrentinoEngineAgent/EngineCoordinator/`

**Gate:**
- [ ] C++ types не видны Swift API
- [ ] add/pause/resume/recheck работают headless
- [ ] ASan/UBSan/TSan runs чисты
- [ ] Нет race/uncaught exception
- [ ] Cancellation/deadline протестированы

---

## WP-05 — XPC protocol v1

**Track:** ENGINE
**Goal:** Связать UI и agent через устойчивый контракт.

**Target files:** `Native/TorrentinoIPC/`, `Native/TorrentinoEngineAgent/Agent/`, `Native/TorrentinoApp/EngineClient/`

**Gate:**
- [ ] Version mismatch handled
- [ ] Duplicate command idempotent
- [ ] Dropped delta → reconciliation
- [ ] Reconnect works
- [ ] Instance change → full snapshot
- [ ] Oversized/invalid payload rejected
- [ ] Unsigned peer rejected
- [ ] Settings rollback/version conflict
- [ ] Hierarchical file paging
- [ ] All contract tests green

---

## WP-06 — Durable persistence/recovery

**Track:** ENGINE
**Goal:** Восстановление после нормального и аварийного завершения.

**Target files:** `Native/TorrentinoEngineAgent/Persistence/`, `Native/TorrentinoEngineAgent/Recovery/`

**Gate:**
- [ ] Три clean restore cycles
- [ ] Repeated kill -9 restore
- [ ] No duplicate/lost records
- [ ] Desired states сохранены
- [ ] Corrupt resume → quarantine/recheck, не crash
- [ ] Corrupt DB → controlled recovery/degraded
- [ ] WAL-only commit восстанавливается
- [ ] clean_shutdown остаётся false при незавершённой фазе
- [ ] Payload не изменён

---

## WP-07 — Core transfer vertical slice

**Track:** PRODUCT
**Goal:** Первый end-to-end usable flow.

**Gate:**
- [ ] UI не polling full list
- [ ] Row identity/focus/scroll стабильны
- [ ] 100-row fixture
- [ ] Metadata/file list не блокирует MainActor
- [ ] Restart сохраняет flow
- [ ] Один torrent error не блокирует другие
- [ ] Untrusted source не может создать путь вне validated root

---

## WP-08 — Native UX completeness

**Track:** PRODUCT
**Goal:** Минимальный, но полноценный daily-use клиент.

**Gate:**
- [ ] Keyboard-only core flow
- [ ] VoiceOver audit
- [ ] Light/Dark/Increase Contrast/Reduce Motion
- [ ] Focus restoration после sheet/reconnect
- [ ] Zero missing String Catalog keys
- [ ] Russian long-string layout
- [ ] No routine modal alerts
- [ ] 100–500 row performance

---

## WP-09 — Fault recovery и resource control

**Track:** PRODUCT
**Goal:** Устранить причины долгосрочных зависаний.

**Gate:**
- [ ] Полная fault matrix зелёная
- [ ] Нет busy-loop
- [ ] Нет глобального stop из-за одной задачи
- [ ] Recovery actions понятны
- [ ] No unexpected folder creation for missing volume

---

## WP-10 — Safe file operations

**Track:** PRODUCT
**Goal:** Сделать move/remove/recheck безопасными.

**Gate:**
- [ ] Файл вне manifest невозможно удалить
- [ ] Keep-data не изменяет payload
- [ ] Failed Trash не удаляет record
- [ ] Partial Trash восстанавливается или guided recovery
- [ ] Crash во время move восстанавливается
- [ ] No permanent delete API

---

## WP-11 — Torrent Creator CPU reference

**Track:** PRODUCT
**Goal:** Production-correct v1/v2/hybrid creator.

**Gate:**
- [ ] v1/v2/hybrid проходят независимую проверку
- [ ] Source не изменяется
- [ ] Cancel не оставляет valid-looking partial output
- [ ] Все edge cases покрыты
- [ ] Creator usable без Metal
- [x] Fresh non-private Creator enables reviewed third-party tiers; visible opt-out removes only recommended tiers
- [x] Manual topology remains exact; private receives no recommendation and still fails closed when empty
- [x] Visible effective tiers equal inspect, commit and parsed `announce-list`; Domain and pinned libtorrent parse pass
- [x] Permanent EN/RU best-effort disclosure is visible; no managed service, guarantee, IPC, persistence or engine change


---

## WP-12 — Metal research

**Track:** RESEARCH
**Goal:** Принять measured ADOPT_METAL или REJECT_METAL.

**Gate:**
- [ ] Все критерии §12 плана выполнены
- [ ] Формальный ADR
- [ ] При REJECT — prototype удалён из release targets
- [ ] При ADOPT — default Automatic + CPU fallback

---

## WP-13 — Diagnostics, security, dependencies

**Track:** RELEASE
**Goal:** Завершить observability и повторно аудировать protections.

**Gate:**
- [x] Diagnostic bundle не раскрывает приватные данные — release-integrity QA pass + structured password-free projection, escaped-secret-hardened redactor, behavioral parity test (FIX lane)
- [x] No secrets — source/bundle scans clean (RELEASE-INTEGRITY-QA-001); runtime-at-rest hardening SEC-1 routed to WP13-SEC-HARDEN-001
- [x] No Critical/High relevant CVE — WP13SecurityAuditor001: libtorrent 2.0.13/2.1.0, boost 1.91.0, openssl 3.5.7 verdict no_critical_high_relevant (SECURITY_FINDINGS.md 2026-08-22)
- [x] Entitlements минимальны — signed entitlements empty dicts, Hardened Runtime, ADR-008 compliant
- [x] Release build self-contained — arm64-only, minOS 13.0, zero Homebrew links, codesign strict valid

---

## WP-14 — Performance qualification

**Track:** RELEASE
**Goal:** Измерить поведение под длительной нагрузкой.

**Gate:**
- [ ] SLO §11 выполнены
- [ ] Нет монотонной утечки
- [ ] Queues bounded, authoritative state не теряется
- [ ] Watchdog не делает false restart
- [ ] Report сохранён

---

## WP-15 — 168-hour stability gate

**Track:** RELEASE
**Goal:** Получить право назвать продукт стабильным.

**Gate:**
- [x] [WP15.D1] Freeze exact Developer ID-signed Release candidate and manifest
- [ ] [WP15.D2] 0 unexpected crashes
- [ ] [WP15.D3] 0 unrecovered hangs
- [ ] [WP15.D4] 0 corrupt payloads or lost records
- [ ] [WP15.D5] 100% reconnect/recovery and deterministic payload recheck
- [ ] [WP15.D6] No monotonic resource growth
- [ ] [WP15.D7] Diagnostic export works under load
- [ ] [WP15.J1] 168-hour evidence reviewed and approved

---

## WP-16 — Signing, notarization и release

**Track:** RELEASE
**Goal:** Доставить проверяемый production DMG.

**Gate:**
- [x] [WP16.D1] Archive/export exact post-WP22 Release candidate with Developer ID
- [x] [WP16.D2] Recursively verify every nested Mach-O, signature, entitlement,
      architecture, minOS, UUID, rpath and local dependency
- [x] [WP16.D3] Notarize and staple the unchanged signed app
- [x] [WP16.D4] Create, sign, notarize and staple final versioned DMG
- [x] [WP16.D5] Validate app and DMG with codesign, stapler, hdiutil and Gatekeeper
      Host checks passed (codesign/stapler/hdiutil/spctl Notarized Developer ID);
      disposable clean-VM matrix skipped by explicit Human decision.
- [x] [WP16.D6] Clean-machine install/update/uninstall and offline trust passed
      Human live-accepted the published build; formal VM matrix skipped by
      Human decision after no unprivileged execution channel existed.
- [x] [WP16.D7] Publish GitHub Release, appcast, SHA-256 and release notes
- [x] [WP16.D8] Download public DMG and match SHA-256, UUID and build manifest
- [x] [WP16.J1] Reviewer approves complete release evidence chain
      Reviewer approved D1-D4 independently; publication and D5/D6 skip were
      ordered by the Human, who live-accepted the exact published build.

---

## WP-17 — Legacy retirement decision

**Track:** RELEASE
**Status:** complete (Human 2026-10-24: prototype not needed; files retained)
**Goal:** Отдельно решить судьбу Tauri-прототипа.

**Gate:**
- [x] Никакого автоматического удаления legacy
- [x] Решение зафиксировано в DECISIONS.md (ADR-025)

---

## WP-18 — Finder Services: «Create with Torrentino»

**Track:** FEATURE (Human-authorized 2026-08-22)
**Goal:** Правый клик по папке/файлу в Finder → Services → «Create with
Torrentino» — приложение открывает Create Torrent sheet с подставленным
источником; весь существующий inspect→commit конвейер без изменений.

**Gate:**
- [x] [WP18.D1] NSServices зарегистрирован в Info.plist
      (NSMenuItem default «Create with Torrentino», NSMessage createTorrent,
      NSSendFileTypes public.folder/public.item, контекст Finder)
- [x] [WP18.D2] AppDelegate: servicesProvider принимает file URLs из pasteboard,
      активирует главное окно и открывает CreateTorrentSheet с preset source;
      множественный выбор → первый элемент; cold-launch покрыт очередью
      pendingCreateSourcePath; auto-inspection по preset (delta-фикс)
- [x] [WP18.D3] XCTest: NSServices запись валидна; handler извлекает первый
      URL из синтетического pasteboard; WP18FinderServicesTests 2/2,
      полный TorrentinoAppTests 50/50 (Main-верификация независимым прогоном)
- [x] [WP18.J1] Reviewer approved (WP18ServiceReviewer001): 0 blockers,
      4 info-residual (coalescing повторных вызовов при открытом листе —
      задокументировано; hand-crafted UUIDs; stub-seam тест-таргета;
      опциональные доп. тесты)

---

## WP-19 — In-app updates: Sparkle 2 + GitHub Releases

**Track:** FEATURE (Human decisions 2026-08-22: GitHub Releases / Sparkle 2 / manual-only UX)
**Goal:** Кнопка «Check for Updates…» в меню приложения: проверка appcast на
GitHub Releases, EdDSA-верификация, диалог обновления. Без фонового поллинга.

**Gate:**
- [x] [WP19.D1] Sparkle 2 добавлен как запинненная зависимость
      (versions.lock + проект), версия зафиксирована
- [x] [WP19.D2] Меню «Check for Updates…» → SPUUpdater проверка вручную;
      SUFeedURL в одном конфигурируемом месте; без авто-проверок при старте;
      корректное поведение при отсутствии сети/404
- [x] [WP19.D3] XCTest: меню-действие вызывает updater; feed URL из единственного
      источника; suite зелёный
- [x] [WP19.J1] Reviewer: поверхность безопасности апдейта (подписи EdDSA
      обязательны, никакого downgrade-приёма, https-only), scope
- [ ] [WP19.H1] HUMAN: сгенерировать EdDSA-ключ (sign_update), опубликовать
      appcast + релиз; вписать боевой URL репозитория

---

## WP-20 — Add-sheet memory: last destination + start/paused choice

**Track:** FIX (Human request 2026-08-22)
**Goal:** AddTorrentSheet запоминает последнюю выбранную папку назначения
и последнее положение переключателя Start paused между запусками;
несуществующий путь не подсаживается (том мог быть отмонтирован).

**Gate:**
- [x] [WP20.D1] Персистентность UI-выбора: последний destination path и
      start-paused хранятся в UserDefaults (app-side), сидируются при
      открытии листа, сохраняются только при УСПЕШНОМ добавлении;
      magnet/URL-ветки не затирают запомненную папку
- [x] [WP20.D2] Stale-path защита: путь подсаживается только если существует
      на диске; иначе тихий фолбэк на текущее поведение
- [x] [WP20.D3] XCTest: правила сидирования/сохранения через изолированный
      UserDefaults suite; suite зелёный
- [x] [WP20.J1] Reviewer: scope, отсутствие записи в engine settings,
      согласованность с ADR «UI не источник правды» (память UI-преференций)

---

## WP-21 — Remove torrent and delete downloaded files

**Track:** FEATURE/FIX (Human request 2026-08-22)
**Goal:** Контекстное меню предлагает два честно различимых действия:
обычный Remove сохраняет данные; destructive «Remove and Delete Files…»
после явного подтверждения удаляет задачу и перемещает её данные в Trash,
используя существующий durable prepare→commit removal flow.

**Gate:**
- [x] [WP21.D1] Context menu: Remove (keep files) + destructive
      Remove and Delete Files…; target IDs берутся из context-menu selection
- [x] [WP21.D2] Confirmation объясняет необратимое действие для задачи,
      Trash-поведение и shared-file protection; Cancel не отправляет команд
- [x] [WP21.D3] ViewModel принимает explicit deleteFiles Bool и передаёт его
      в PrepareRemovalRequest; существующий false-путь не меняется
- [x] [WP21.D4] XCTest spy: false/true request wiring, confirm/cancel routing;
      полный suite зелёный
- [x] [WP21.J1] Reviewer: destructive UX, shared-file semantics, multi-select,
      durable retry/pending-removal поведение не сломано

---

## WP-22 — Browser magnet dispatch and transparent logo

**Track:** FIX (Human request 2026-08-23)
**Goal:** Browser magnet links launch Torrentino and enter the existing add
pipeline exactly once; every shipped logo surface uses the existing transparent
brand artwork unchanged, with no added matte/background.

**Gate:**
- [x] [WP22.D1] LaunchServices magnet dispatch works for cold and warm app
      launches, routes one valid URI through the existing add pipeline, brings
      Torrentino forward, and does not duplicate delivery
- [x] [WP22.D2] Dock/app, menu-bar and in-app logo resources use the existing
      transparent 1024px mark unchanged, including its intentional white
      outline, with no added background or developer-local absolute-path fallback
- [x] [WP22.D3] Final LaunchServices-selected Torrentino bundle shows both
      empty-state actions, Add Torrent and Create Torrent, and each opens its
      existing sheet; no stale build may masquerade as the current app
- [x] [WP22.D4] Current Torrentino bundle launches without AppDelegate.init
      crash; SwiftUI gets a real production no-argument delegate initializer
      while test injection preserves D1 cold/warm and dedup coverage
- [x] [WP22.D5] Selected/skipped file priorities reach libtorrent before the
      durable selection is persisted; asynchronous priority application uses a
      bounded exact read-back barrier and fails closed for `.torrent` and magnet
      records
- [x] [WP22.D7] A temporary magnet handle retrieves complete metainfo with
      `upload_mode | default_dont_download` and zero payload; commit applies the
      selected priorities and paused state before clearing the guard
- [x] [WP22.D8] `AddOperationID` owns a bounded ephemeral metadata lifecycle
      with additive IPC phase/files/polling, duplicate reuse, typed timeout,
      Cancel cleanup, UI-disconnect TTL and restart reconciliation
- [x] [WP22.D9] Pasted and cold/warm browser magnets enter the existing Add
      Torrent preview exactly once, show the selectable file tree, and commit
      only after explicit destination/start confirmation; immediate `addMagnet`
      auto-commit is removed
- [x] [WP22.D10] Engine transport failure shows a truthful empty library and
      actionable unavailable state; production never injects fixture/demo
      torrents, and the engine restart action remains available
- [x] [WP22.D6] Cold LaunchServices magnet launch instantiates the SwiftUI main
      window and makes it key/frontmost while AppDelegate remains the sole URI
      data owner and the event creates at most one transfer
      Human live proof on 2026-08-25 confirmed the fixed Developer ID Release
      build inspects magnets, shows the file tree and adds successfully across
      cold and warm clients after the AgentRuntime lifetime root.
- [x] [WP22.O1] Focused XCTest plus a built-app `open magnet:…` smoke prove
      single delivery; packaged AppIcon and runtime logo preserve transparency
      Focused tests, packaged transparency gates and live cold/warm smoke are
      closed green.
- [x] [WP22.J1] Reviewer approves URL-event ownership, cold/warm behavior,
      duplicate protection, resource packaging and visual scope
      Reviewer WP22D6J1RelaunchReviewerR3 approved the lifetime root, exact
      mutual peer validation, probe cleanup and D7/D8/D9 fixture contracts.
      Human live proof then closed the deferred cold/warm multi-client magnet
      smoke against the signed Release candidate.

### [WP16-D1-D4-ATTEMPT-001] Apple rejection — archive/export required
- Main verified notary submission `2a4dd960-c251-490e-acc6-f3c2b1b5c53b`
  returned `Invalid`/4000. The copied test Release has Developer ID identities
  but no secure timestamps; Sparkle Autoupdate, Updater, Installer and
  Downloader remain ad-hoc.
- No app ticket was stapled and D4 was not attempted. The next approach is a
  clean Developer ID archive/export from the exact committed post-WP22 source,
  not recursive patch-signing of the copied test bundle.

### [WP16-D1-D4-REVIEW-001] Approved
- Reviewer independently confirmed exact commit/archive provenance, seven
  timestamped Developer ID Mach-O signatures, both Apple `Accepted`
  submissions, app/DMG stapling, mounted-app hash/UUID identity and final
  SHA-256 `1de21781dd2e6dda7209fd79dd59c8c9fddc4a2c5bc7782dfc9d9c33a48706a3`.
- D5-D8 and final J1 remain open.

### [WP16-SECURITY-001] Scoped release audit complete
- Human-approved read-only audit found no Critical/High/Medium release blocker.
  Two bounded Low races (`SEC-001`, `SEC-002`) and two informational residuals
  (`SEC-003`, `SEC-004`) are recorded in `AI/FEEDBACK.md`.

### [WP16-PUBLISHED] Release v1.0.0 live — Human directive
- The Human launched the exact notarized Release export
  (`build/release/archive-1.0.0-1/exported/Torrentino.app`), confirmed it
  works, and ordered publication with all older builds removed.
- Published public GitHub Release `v1.0.0` at commit `5df22a5` with
  `Torrentino-1.0.0.dmg`, `.dmg.sha256` and EdDSA-signed `appcast.xml`.
  Public download verified byte-identical, SHA-256
  `1de21781dd2e6dda7209fd79dd59c8c9fddc4a2c5bc7782dfc9d9c33a48706a3`;
  repo made public by Human decision so downloads and Sparkle updates work.
- Formal clean-VM D5/D6 matrix was skipped by explicit Human decision after
  the disposable-VM channel proved impossible without privileged provisioning;
  Human live-accepted the published build instead. D1-D4 remained
  Reviewer-approved throughout; no artifact was rebuilt after approval.
- Deleted per Human directive: test/Debug/Release leftovers
  (`build/Torrentino-test.app*`, rejected `build/release/Torrentino.app` +
  rejected app ZIP, prior v1.0.0 backup, stale app bundles under
  `build/wp22-*` and `Native/.build/WP22D6XPC003*`). The immutable chain
  `build/release/Torrentino-1.0.0.dmg` + manifest + `archive-1.0.0-1` is kept.

---

## WP-23 — Add pipeline: confirm-before-download, truthful progress, durable file selection

**Track:** FIX (Human bug report 2026-09-03 with verified root causes)
**Risk:** high
**Goal:** Добавление .torrent не должно качать байт до подтверждения папки и
нажатия Download; прогресс и размеры в строке отражают только выбранные файлы
и реально скачанные байты; выбор файлов переживает перезапуск; назначенная
папка единственная точка записи payload.

**Human-reported symptoms (ground truth):**
1. Строка показывает «18.5 GB of 18.5 GB» (завершено) при State=Downloading и
   реальных 6.2 MB/s — интерфейс считает объёмом скачивания allocation.
2. Новый .torrent иногда сохраняется в Downloads вместо выбранной папки или
   дублируется в обеих.
3. Выбор файлов не переживает перезапуск: галочки снова на всех файлах,
   нежелательные файлы начинают качаться заново.
4. Скачивание начинается до выбора папки назначения и нажатия Download;
   первые байты летят в Downloads.
5. Ручная проверка Debug 1.0.1 (1) 2026-09-06: при выбранном только первом
   файле строка показывает «13.29 GB of 13.29 GB», хотя State=Downloading и
   фактическая скорость остаётся около 4 MB/s.

**Verified root causes (Main investigation, 2026-09-03):**
- RC-1 (symptoms 1, 5; corrected after Human retest 2026-09-06):
  `Native/TorrentinoEngineBridge/bridge/EngineBridge.cpp:717` публикует
  `downloaded_bytes` из `torrent_status.total_done`, тогда как
  `total_size` на строке 722 берётся из `torrent_status.total_wanted`.
  Эти счётчики имеют разную область: `total_done` включает все имеющиеся
  куски, в том числе куски файлов с priority 0, а `total_wanted` содержит
  только выбранные файлы. UI затем корректно зажимает несопоставимый
  числитель до selected total и преждевременно рисует «X of X».
  Документированная пара libtorrent для selected-file progress —
  `total_wanted_done / total_wanted`; session-счётчик `total_download`
  также не является допустимым fallback для verified wanted bytes.
- RC-2 (symptoms 2, 4): UI-шит подтверждает только превью
  (`AddTorrentInspectionPresentation.canCommit` — FixtureLibrary.swift:295),
  папка опциональна: `saveLocation()` возвращает nil при отсутствии выбора
  (AddTorrentSheet.swift:300-302), и `handleCommitAdd` молча фолбэчит на
  `configuredSaveLocation()` = Downloads (TransferCoordinator.swift:1278,
  AgentRuntime.swift:365-371). Дублирование возникает из механизма
  переадмиссии: запись с несуществующим engineID добавляется в сессию заново
  (admit → makeSpecification, TransferCoordinator.swift:1458-1516) по
  saveLocation записи, в то время как первый admission commitAdd уже успел
  начать качать в старую папку (или наоборот после move) — два физических
  дерева появляются при расхождении record.saveLocation и фактического
  save_path живого handle.
- RC-3 (symptom 3): выбор файлов НЕ персистится вовсе. `handleCommitAdd`
  пишет в SQLite только location/trackerTiers/metainfo (1340-1363),
  `handleSetFileSelection` (1636-1684) обновляет только in-memory record и
  никогда не вызывает persistence; `restoreFromPersistence` всегда
  восстанавливает `fileSelection: []` (TransferCoordinator.swift:444), и
  admission для restored записи идёт со spec БЕЗ приоритетов
  (makeSpecification 1560-1577: нет поля priorities в AddSpecificationDTO) —
  libtorrent качает все файлы.
- RC-4 (symptom 4): для .torrent inspect НЕ создаёт handle (только для
  magnet, 1121-1154), но admission commitAdd (1416-1417) добавляет торрент в
  сессию немедленно с `paused: false`, если startPaused не установлен; UI
  показывает превью ДО коммита, но сам коммит происходит по кнопке Download
  — когда Human видит «качается до подтверждения», это коммит по
  умолчанию-кнопке (default action) при фокусе или путь URL-add
  (addTorrentFileURL:918-937), который инспектирует и коммитит одной
  транзакцией без шита. Magnet-ветка качает метаданные сразу (это ок),
  но guard снимается по commit — проверить, что никакой стартовый «прогрев»
  не начинается до commit.

**Target files:**
- `Native/TorrentinoApp/Features/AddTorrentSheet.swift`
- `Native/TorrentinoApp/Features/AddSheetPreferences.swift`
- `Native/TorrentinoApp/Features/TorrentListViewModel.swift`
- `Native/TorrentinoApp/Features/FixtureLibrary.swift`
- `Native/TorrentinoEngineAgent/Transfer/TransferCoordinator.swift`
- `Native/TorrentinoEngineAgent/Transfer/TransferRecord.swift`
- `Native/TorrentinoEngineAgent/Transfer/TorrentAdder.swift`
- `Native/TorrentinoEngineAgent/Transfer/BridgeTransferEngine.swift`
- `Native/TorrentinoEngineAgent/EngineCoordinator/EngineCoordinator.swift`
- `Native/TorrentinoEngineAgent/EngineCoordinator/EngineBridgeDTOs.swift`
- `Native/TorrentinoEngineAgent/Persistence/PersistenceStore.swift`
- `Native/TorrentinoEngineBridge/bridge/EngineBridge.h`
- `Native/TorrentinoEngineBridge/bridge/EngineBridge.cpp`
- `Native/TorrentinoEngineBridge/bridge/bridge_smoke.cpp`
- `Native/TorrentinoEngineBridge/adapter/EngineBridgeAdapter.mm`
- `Native/TorrentinoIPC/Commands.swift`
- `Native/Tests/TorrentinoAppTests/`
- `Native/Tests/TorrentinoEngineAgentTests/`
- `Native/TorrentinoEngineBridge/scripts/qa/`

**Change specification:**
1. [WP23.D1] Confirm-before-download для .torrent: инспекция остаётся pure
   (без handle), НО `commitAdd` получает обязательный `saveLocation` (nil →
   typed fault `invalidPayload("saveLocation is required")`); UI: до выбора
   папки кнопка Download disabled с подсказкой; `AddSheetPreferences.seed()`
   больше не подставляет «/downloads» молча — дефолт берётся из engine
   settings (loadDefaultDownloadLocation уже есть), и при отсутствии выбора
   шит показывает его явно. Коммит создаёт торрент сразу с полным вектором
   приоритетов через расширение AddSpecificationDTO (поле `filePriorities`,
   опциональное, additive wire-compatible).
2. [WP23.D2] Durable file selection: persistence schema v4 —
   `session_value`-based per-torrent selection payload (checksum/generation
   discipline как у tracker topology); `handleSetFileSelection` пишет
   selection ДО публикации deltas; `restoreFromPersistence` читает selection
   и передаёт его в `makeSpecification`; admission applying restored selection
   через engine.setFileSelection до resume (exact read-back barrier уже есть)
   для engineID-записей.
3. [WP23.D3] Truthful selected progress: bridge публикует
   `downloaded-bytes = torrent_status.total_wanted_done` в паре с
   `total-size = torrent_status.total_wanted`; `total_done` и session
   `total_download` недопустимы как selected-byte numerator.
   `applying(status:)` не синтезирует totals; завершение возможно только при
   полном wanted payload и activity `.seeding`/`.idle`. AggregateStats
   считается от records, а не от engine.health.
4. [WP23.D4] Destination integrity: при commit с движком уже живущим под
   другим save_path → typed fault duplicateSavePath с recoverable
   action moveStorage (существующий move flow), никакого молчаливого
   пере-add в другую папку; admission re-add использует record.saveLocation
   только когда handle отсутствует (уже так), а при наличии живого handle с
   другим фактическим путём — fault.
5. [WP23.D5] STRICT selection (Human directive 2026-09-03, supersedes
   select-all default): качается РОВНО то, что пользователь отметил.
   Превью НЕ препопулирует selectedPaths всеми файлами; пустой выбор →
   Download disabled (нельзя подтвердить «всё подряд»); unmapped file в
   векторе приоритетов = skip (0), НЕ normal; пустая selection в
   effectiveTotalBytes = 0, НЕ полный размер. Правило «ничего не выбрано →
   ничего не качается» выполняется по построению во всех трёх путях:
   commit add-spec, setFileSelection, restore re-admission.
6. [WP23.O1] Objective gates: полный TorrentinoAppTests +
   TorrentinoEngineAgentTests зелёные serial на чистом DerivedData; WP-23 QA
   script PASS; детерминированная bridge-регрессия доказывает случай
   `total_done >= total_wanted`, но `total_wanted_done < total_wanted`, и
   публичный `downloaded-bytes` остаётся равен `total_wanted_done`.

**Gate:**
- [x] [WP23.D1] .torrent commit требует явного saveLocation; nil → typed
      fault; UI блокирует Download до выбора папки; приоритеты едут в
      спецификации add (additive DTO), ничего не качается до подтверждения.
- [x] [WP23.D2] Выбор файлов персистится (schema v4), восстанавливается при
      рестарте и применяется к движку до resume; галочки совпадают после
      перезапуска. Missing/corrupt row = legacy all-normal; explicit row =
      strict default-deny (Reviewer R1 resolved).
- [x] [WP23.D3] Прогресс/размер/завершение используют сопоставимую пару
      `total_wanted_done / total_wanted`; bridge никогда не подставляет
      `total_done` или session `total_download` в selected downloaded bytes;
      при живой скорости и неполном wanted payload UI не показывает «X of X».
- [x] [WP23.D4] Назначенная папка — единственная точка записи; расхождение
      фактического save_path живого handle с записью → typed fault +
      moveStorage recovery; дублирование исключено (tester divergence
      tests green).
- [x] [WP23.D5] STRICT selection: качается только отмеченное; пустой выбор
      запрещает Download; unmapped = skip; пустая selection = 0 байт и
      ничего не качается во всех путях (add-spec, setFileSelection,
      restore). URL-add идёт через тот же sheet-гейт (Reviewer R2 resolved).
- [x] [WP23.O1] Main 2026-09-06: deterministic bridge smoke PASS
      (`0 / 16384` при `total_done=32768`); clean build SUCCEEDED; serial
      TorrentinoAppTests 113/113 + TorrentinoEngineAgentTests 274/274;
      WP-23 QA script PASS (4 app + 14 agent).
- [x] [WP23.J1] Reviewer WP23ProgressReviewer002 подтвердил
      `total_wanted_done / total_wanted`, неизменный wire key/DTO shape,
      deterministic skipped-file regression и full-selection partial/complete
      non-regression; verdict approved (2026-09-06). Round 1
      changes_requested и round-2 approval 2026-09-03 остаются историей
      первоначального WP-23 implementation.
- [x] [WP23.J2] Human runtime validation на исправленном Debug 1.0.1 (1):
      при уже имеющихся priority-0 данных и неполном selected wanted payload
      строка остаётся ниже `X of X` во время Downloading; Human подтвердил
      «все хорошо» 2026-09-06.
- [x] [WP23.O2] Dedicated corrective Tester после Human validation:
      coverage gap-hunt, deterministic bridge progress regression и WP-23 QA
      script проходят без selection/destination/confirm-before-download
      regressions; product source остаётся нетронутым.
- [x] [WP23.O3] Main final gates после Tester: clean serial
      TorrentinoAppTests + TorrentinoEngineAgentTests, сохранённый xcresult,
      WP-23 QA script и `Legacy/` cleanliness подтверждены перед closure.

## WP-24 — Torrentino 1.0.1 notarized release and in-app update

**Status:** Complete (2026-09-06)

**Risk:** high

**Goal:**
- Publish Torrentino 1.0.1 as a Developer ID-signed, Apple-notarized,
  stapled arm64 DMG that passes Gatekeeper, and expose it through the existing
  Sparkle `Check for Updates…` flow from the public v1.0.0 build.

**Confirmed prerequisites (Main, 2026-09-06):**
- Developer ID Application identity
  `Stichting Kadamba Foundation (438UQRF7JV)` is valid in the local keychain.
- `notarytool` keychain profile `Torrentino` authenticates successfully.
- GitHub CLI is authenticated for `Pavan-Gopa`; remote is
  `https://github.com/Pavan-Gopa/Torrentino.git`; default branch is
  `native-macos`.
- Sparkle 2.9.6 `generate_appcast` / `generate_keys` tools are present, and
  local account `Pavan-Gopa-Torrentino` resolves to the public EdDSA key
  already embedded in `Native/TorrentinoApp/Info.plist`.

**Target files and artifacts:**
- `Native/Torrentino.xcodeproj/project.pbxproj`
- Existing WP-23 product/test files in `Native/`
- `scripts/release.sh` (execute; change only for a proven release blocker)
- `artifacts/release/1.0.1-2/`
- Git tag/release `v1.0.1`

**Change specification:**
1. [WP24.D1] Keep marketing version `1.0.1` and set build number to `2` in
   every project configuration. Sparkle's current public v1.0.0 appcast uses
   internal version `1`; the new release must be strictly monotonic.
2. [WP24.O1] Main source gates: clean serial TorrentinoAppTests +
   TorrentinoEngineAgentTests, WP-23 QA, `Legacy/` cleanliness, updater menu /
   HTTPS feed / EdDSA public-key binding, and release-version checks.
3. [WP24.J1] Reviewer verifies the minimal version change, monotonic Sparkle
   contract, existing updater wiring, and absence of release-security
   regression before publication.
4. [WP24.O2] Commit the validated product source/configuration, run the
   fail-closed release preflight from that clean product tree, and push the
   release source commit to GitHub's default `native-macos` branch. Never stage
   generated artifacts, DerivedData, Graphify output, credentials, or private
   Sparkle key material.
5. [WP24.O3] Execute the existing fail-closed release pipeline for 1.0.1 (2):
   Developer ID archive/export, deep strict codesign verification, app
   notarization/stapling, DMG packaging/signing/notarization/stapling,
   `stapler validate`, `spctl`, `hdiutil verify`, hashes, and evidence manifest.
6. [WP24.O4] Generate `appcast.xml` with pinned Sparkle 2.9.6 and account
   `Pavan-Gopa-Torrentino`; require version `2`, short version `1.0.1`, exact
   GitHub HTTPS enclosure URL, and an EdDSA signature matching
   `SUPublicEDKey`.
7. [WP24.O5] Create tag and GitHub Release `v1.0.1`, upload the verified DMG,
   checksum, release manifest/evidence, and `appcast.xml`, mark it latest, and
   verify every public asset URL and checksum.
8. [WP24.O6] Verify the public installer and updater end to end: downloaded DMG
   passes Gatekeeper and stapler validation; the live
   `releases/latest/download/appcast.xml` advertises 1.0.1 (2), and a prior
   build-1 app can discover the update from `Check for Updates…`.
9. [WP24.O7] Persist final release evidence, hashes, notarization request IDs,
   Git refs, and live URLs; commit and push only the intended non-secret
   workflow/release records or explicitly report any unrelated local-only
   workflow upgrade that remains outside the product release.

**Gate:**
- [x] [WP24.D1] Product version is 1.0.1 (2) in every release configuration
      and is strictly newer than the public Sparkle build version 1.
- [x] [WP24.O1] Source/test/version gates pass from the intended release
      source with `Legacy/` unchanged.
- [x] [WP24.J1] Fresh Reviewer approval recorded before commit/publication.
- [x] [WP24.O2] Validated source commit exists on GitHub `native-macos` and
      release preflight passes from the clean product tree; no generated
      artifacts, secrets, or private update key are committed.
- [x] [WP24.O3] App and DMG are Developer ID-signed, Apple notarization is
      Accepted, tickets are stapled and validated, and Gatekeeper accepts the
      installer/app.
- [x] [WP24.O4] Appcast has exact 1.0.1 (2) metadata, public HTTPS enclosure,
      and a valid EdDSA signature bound to the embedded public key.
- [x] [WP24.O5] Tag/release `v1.0.1` and all verified assets are public; hashes
      match the local notarized artifacts.
- [x] [WP24.O6] Fresh public download passes installer checks and the prior
      build-1 application discovers 1.0.1 (2) through its in-app updater.
- [x] [WP24.O7] Final Git/source/release/workflow boundaries and evidence are
      durable and accurately reported.

---

## WP-25 — Magnet preflight save-path: destination integrity for the commit path

**Track:** FIX (Human bug report 2026-09-06 with verified root cause)
**Risk:** high
**Status:** complete (Human 2026-10-24: magnet destination works)

**Goal:** Магнит-добавление пишет payload строго в подтверждённую папку;
запись, inspector и фактический save_path неразделимы; расхождение
детектируется и не стартует payload в старой папке.

**Human-reported symptom (ground truth):** Add-sheet/инспектор показывают
«Save Location: /Users/pavan/Movies», но payload пишется в
/Users/pavan/Downloads (три торрента 2026-09-06: e388…, 9dbe…, 3c6d…).

**Verified root cause (Main, 2026-09-06, live evidence):**
1. Магнит-префлайт создаёт metadata-only handle с
   `savePath: configuredSaveLocation()` = Downloads
   (TransferCoordinator.swift:1144-1151); коммит продвигает тот же handle
   через `commitMetadataOnly` (bridge EngineBridge.cpp:1414-1466), который
   не меняет save_path; `torrent_location` при этом уже Movies.
2. RC-2: progress queried only accurate download counters, omitting
   query_save_path. The bridge emitted an empty path, leaving detection blind.

**Change specification:**
1. [WP25.D1] Сведение live handle к подтверждённой папке при
   metadata-only коммите: проверка фактического save_path против
   request.saveLocation; при расхождении typed fault + recoverable
   moveStorage; после успеха фактический save_path == record.saveLocation
   (exact read-back). Механизм зафиксирован Архитектором — см. Decision.
2. [WP25.D2] RC-2: детерминированный тест вскрывает, почему отсутствовал
   pump-дивергенс-warning; детектор чинится (warning каждый pump +
   health .waitingForVolume, пока расхождение живо).
3. [WP25.D3] Молчаливый payload-старт до подтверждения остаётся
   запрещённым (ADR-023); метаданные до коммита разрешены.
4. [WP25.O1] Гейты: сериальные suites на чистом DerivedData; WP-23 QA
   PASS; новый детерминированный тест preflight-A → commit-B:
   фактический save_path == B (или fault + успешный moveStorage), в A
   после коммита payload не появляется.
5. [WP25.J1] Reviewer: минимальность, ADR-022/023 без регрессий
   (guard-порядок, exact read-back), wire-совместимость, никаких
   молчаливых пере-add.
6. [WP25.J2] Human runtime validation: магнит с Movies пишет строго в
   Movies; inspector показывает фактическое расположение.

**Decision (2026-09-06, WP25DestArchitect001):** bridge-side сведение —
optional `savePath` in guarded `commitMetadataOnly`; reuse bounded
`move_storage(dont_replace)` before priority application and guard release.
Return the verified effective path. Add `query_save_path` to the existing
progress status query; no additional polling subsystem.
Полный бриф: agent://WP25DestArchitect001

### Do
- [x] [WP25.D1] Metadata-only commit сводит live handle к
      подтверждённому saveLocation; расхождение → typed fault +
      moveStorage recovery; payload не пишется в старую папку после коммита.
- [x] [WP25.D2] Детерминированный тест фиксирует причину отсутствия
      pump-дивергенс-warning; детектор обнаруживает живое расхождение.
- [x] [WP25.D3] No payload before confirmation; metadata preflight remains allowed (ADR-022/023).

### Objective gates
- [x] [WP25.O1] Native smoke, Swift bridge, clean serial app/agent suites and WP-23 QA: `bash Native/TorrentinoEngineBridge/scripts/test_bridge_headless.sh && bash Native/TorrentinoEngineBridge/scripts/test_bridge_swift.sh && xcodebuild clean test -project Native/Torrentino.xcodeproj -scheme Torrentino -destination 'platform=macOS,arch=arm64' -derivedDataPath artifacts/wp25-verification/DerivedData -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 -only-testing:TorrentinoAppTests -only-testing:TorrentinoEngineAgentTests CODE_SIGNING_ALLOWED=NO > artifacts/wp25-verification/xcode.log 2>&1 && bash Native/TorrentinoEngineBridge/scripts/qa/test_wp23_add_pipeline.sh`

### Judgment gates
- [x] [WP25.J1] Reviewer approves correctness, destination retry, guard ordering and compatibility.
- [x] [WP25.J2] Human validates Movies destination and remembered destination on subsequent adds. Human 2026-10-24: magnet checked, it works.
## WP-26 — Reliable full removal of complete and partial payloads

**Pipeline:** standard
**Risk:** high
**Status:** complete (Human confirmed Debug 2026-09-07)

### Do
- [x] [WP26.D1] Fix manifest ownership, partial payload handling and engine quiescence without weakening Trash-only, identity, shared-file or durable retry safety.
- [x] [WP26.D2] Reproduce removal failures with isolated files and retain regressions for completed, partial, shared and replacement cases; verify source torrent semantics.
- [x] [WP26.D3] Multi-file on-disk layout is `saveLocation/metainfo.name/file.path` (libtorrent). Manifest, payloadRoot and payloadFiles must use that prefix. Do not treat missing-at-`saveLocation/file.path` as trashed when payload lives under `name/`. Trash the name directory only when empty after files. Single-file remains `saveLocation/name`.

### Objective gates
- [x] [WP26.O1] Removal regressions: `TMPDIR=/tmp/wp26-tmp xcodebuild test -project Native/Torrentino.xcodeproj -scheme Torrentino -destination 'platform=macOS,arch=arm64' -derivedDataPath /Users/pavan/Library/Developer/Xcode/DerivedData/Torrentino-wp26-rebuild -parallel-testing-enabled NO -only-testing:TorrentinoEngineAgentTests/WPSafeFileOperationsTests CODE_SIGNING_ALLOWED=NO`
- [x] [WP26.O2] Isolated production-path smoke proves complete and partial payload removal including a multi-file torrent with a name directory; unrelated files retained.

### Judgment gates
- [x] [WP26.J1] Reviewer approves deletion boundaries, name-directory layout, missing-file handling and durable recovery.
- [x] [WP26.J2] Tester verifies regressions and real file-system results without touching Human payloads.

## WP-27 — Menu-bar compact current downloads

**Pipeline:** standard
**Risk:** medium
**Status:** open
**Goal:** Показать текущие загрузки без открытия главного окна, в уже существующем пункте меню-бара, и выпустить это обновлением приложения.

**Decision (2026-10-24, Human «Подтверждаю»):** accepted package from `WP27CompactArch5`. No ADR: additive and reversible. D2 implements. D3 ships only after review, QA, and a verified build. Human later chose to ship 1.0.3 without the isolated tester payload, then verified the installed menu and closed the step.

Accepted:
1. One existing `NSStatusItem`. No second item, `MenuBarExtra`, or popover.
2. Current-work rows only, each with a bar and percent. If no honest percent exists, show status. No seeding history.
3. Running: Pause. Paused: Play. Finished: folder button and row click reveal. Reuse `pauseIDs`, `resumeIDs`, `revealTorrentFolder`. Pause and Play keep the menu open.
4. Every downloading row is visible, with no cap, including after relaunch. A this-run pause stays «На паузе» with Play whether Pause was pressed in the menu or the main window. Closing and reopening the menu keeps it. It leaves on Play, completion, removal, or quit. Pre-launch pauses do not appear; Play in the main window brings the downloading row back.
5. Steady bottom-right dot on a copy of the logo. No blink, logo not recolored. Orange while a download is running. Green for an unseen finish. Green wins.
6. Green clears only when the status-item menu opens. Main-window focus does not clear it. Orange is not the acknowledgement lamp.
7. The finished row is shown once, on the open that clears green.
8. A completion while the menu is open counts as seen.
9. Attention ignores banner settings and lives only in memory.
10. Pause/Play errors stay in the main window. Space or volume blocks stay hidden, as in the Downloads filter.
11. After launch, checking torrents may show as «Проверка» with orange. No false green on launch.
12. Release is D3, not part of D2.

Rejected: non-interactive rows, banner-driven attention, a new engine or IPC path, SwiftUI menu rows, blink, a recolored logo, window-key acknowledgement, a menu-only pause map, dropping a pause when its id disappears, and an 8-row cap.

### Do
- [x] [WP-27.D1] Architect design confirmed by Human 2026-10-24. No product edits in that item.
- [x] [WP-27.D2] Implement the confirmed menu-bar surface, strings, project membership, and tests. Do not touch the engine, IPC, view model, versions, or Human downloads.
- [x] [WP-27.D3] Ship 1.0.3 (build 4) after Human waived the live menu check. Tag `v1.0.3`, source `fd107cd`. Do not replace `/Applications`.

### Objective gates
- [x] [WP-27.O1] `TMPDIR=/tmp/wp27-tmp xcodebuild test -project Native/Torrentino.xcodeproj -scheme Torrentino -destination 'platform=macOS,arch=arm64' -derivedDataPath /Users/pavan/Library/Developer/Xcode/DerivedData/Torrentino-wp26-rebuild -parallel-testing-enabled NO -only-testing:TorrentinoAppTests/WP27MenuBarDownloadsTests CODE_SIGNING_ALLOWED=NO`
- [x] [WP-27.O2] (close-only) `TMPDIR=/tmp/wp27-tmp xcodebuild test -project Native/Torrentino.xcodeproj -scheme Torrentino -destination 'platform=macOS,arch=arm64' -derivedDataPath /Users/pavan/Library/Developer/Xcode/DerivedData/Torrentino-wp26-rebuild -parallel-testing-enabled NO -only-testing:TorrentinoAppTests CODE_SIGNING_ALLOWED=NO`

### Judgment gates
- [x] [WP-27.J1] Reviewer approves row rules, badge, acknowledgement, command reuse, and that the engine, IPC, and view model were not changed.
- [x] [WP-27.J2] Human verified the installed 1.0.3 menu on 2026-10-24 and closed the step. The isolated tester payload was not run.
