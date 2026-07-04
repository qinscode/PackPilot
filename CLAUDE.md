# CLAUDE.md — PackPilot

Guidance for working in this repo. PackPilot is a **macOS SwiftUI app**: an npm/monorepo
launcher. Point it at a folder, it discovers every `package.json`, and lets you
run/stop/restart scripts with live logs, plus check & apply dependency updates.

## Build & run

```bash
swift build                 # type-check / compile (both targets)
swift run                   # build + launch the app (a window appears)
.build/debug/PackPilot            # run the already-built binary
scripts/make-app.sh         # package a real PackPilot.app (bundles AppIcon.icns)
```

- **No Xcode project** — pure SwiftPM package with **two executable targets**:
  `PackPilot` (the app) and `ExpoProbe` (a headless pty diagnostic — see below).
  `Package.swift` pins `// swift-tools-version: 6.0`, `platforms: [.macOS(.v14)]`,
  **`swiftLanguageMode(.v5)`** (relaxed concurrency — keep it; strict Swift 6 mode
  would flag the pipe-reader/main-actor hops everywhere), and depends on
  **SwiftTerm** (used by `TerminalConsoleView` + `ExpoProbe`).
- Under `swift run` there's **no app bundle**, so the Dock icon and brand mark come
  from `Sources/PackPilot/Resources/` (`AppLogo.png`, `MenuBarIcon.png`) set at
  launch. `scripts/make-app.sh` builds a proper `.app` that gets its icon from
  `AppIcon.icns`.
- Requires Xcode 16+ toolchain. Runs **non-sandboxed** (it spawns local processes).
- To smoke-test from an agent: launch in background, `sleep`, check `pgrep`, then
  `pkill -f '.build/debug/PackPilot'`. The running app holds the old binary — **rebuild +
  relaunch** to see changes (a running instance never hot-reloads). Note: with
  **"Run in background"** on, closing the window only hides it and `pkill` is the
  reliable way to fully stop the app.

## Architecture

Layered, value-types-first. `@MainActor` singletons (`*.shared`) are injected as
`environmentObject`s in `PackPilotApp`.

```
Models/      Pure Sendable value types (no UI, no I/O)
  PackageManagerKind   npm/yarn/pnpm/bun: lockfiles, run/outdated/update commands
  NpmProject           a discovered package (path is the stable id)
  TaskModels           RunState, LogLine, LogKind, RunningTask
  OutdatedDependency   + UpdateKind (semver-diff → patch/minor/major)
  RunStats             RunStat + recommendation scoring (drives Dashboard picks)
  ANSI                 UI-free SGR: strip codes or tokenize a line into segments
Services/    Logic & state (mostly @MainActor ObservableObject singletons)
  AppSupport           resolves the Application Support dir; migrates old PUI/ folder
  ShellEnvironment     resolves the real login PATH once (nvm/Homebrew)
  PackageScanner       recursive package.json discovery + PM detection (pure, off-main)
  ProjectStore.shared  discovered projects, scan roots, PM overrides; persists JSON
  ProcessRunner        ONE launched process: posix_spawn + pipes + group kill
  ProcessManager.shared owns all RunningTasks, log buffers, restart/dismiss
  ConsoleController.shared which task the global console shows + expanded state
  RunHistoryStore.shared per-script launch counts & durations → recommendations; persists JSON
  DependencyChecker    runs `<pm> outdated`, parses npm/pnpm/yarn JSON shapes
  CommandSession       standalone streaming run for one-off cmds (dep updates)
  SettingsStore.shared user prefs (console font, grace secs, glows, dock/menu-bar…); persists JSON
  StatusBarController  owns the menu-bar item + native NSMenu hosting SwiftUI content
Design/      Theme tokens, glass modifier, AppBackground, WindowEffects, LinkScanner
  Brand                logo + monochrome menu-bar glyph, loaded from Resources
  ConsoleHighlight     LogLine → styled AttributedString (ANSI colors / patterns / links), cached
Views/       SwiftUI. ContentView = sidebar + floating detail panel
  OverviewView         the Dashboard: stat cards, "Running now", "Recommended"
  DependenciesView     `<pm> outdated` results, multi-select + apply via CommandSession
  LogConsoleView       the single global console (tabs across all launched tasks)
  ConsoleTextView      whole buffer as ONE selectable NSTextView (native ⌘A/copy)
  TerminalConsoleView  SwiftTerm pty PoC (real forkpty terminal; see gotchas)
  StatusBarMenu        the menu-bar dropdown's SwiftUI content
```

Data flow: `ProjectStore` discovers → `SidebarView`/`OverviewView` list →
`ProjectDetailView` runs scripts via `ProcessManager` → `LogConsoleView` (driven by
`ConsoleController`) shows logs. Each launch also feeds `RunHistoryStore`, whose
recommendations surface on the Dashboard.

## Hard-won lessons / gotchas (read before touching these areas)

### Process spawning — `ProcessRunner`
- Uses **`posix_spawn` with `POSIX_SPAWN_SETPGROUP` (pgroup 0)**, not Foundation
  `Process`, so the child gets its own process group (`pgid == pid`). Stop =
  **`kill(-pid, SIGTERM)`** then `SIGKILL` after a grace period. This is the whole
  reason it works: `npm run dev` forks `node`; killing only npm orphans the
  dev-server. Group-kill takes down the tree. Don't "simplify" back to `Process`.
- Command is `/bin/zsh -lc "cd <dir> && exec <pm> run <script>"`. `exec` makes the
  package manager replace the shell so `pid` maps to it.
- Pipes use `readabilityHandler` (background queue) with manual line-splitting on
  `0x0A`; ANSI escapes are stripped (`stripANSI`). A `waitpid` thread reports exit.
  All callbacks hop to `@MainActor` before touching published state.

### PATH — `ShellEnvironment`
- GUI apps **don't inherit the terminal's PATH**, so nvm/Homebrew tools aren't
  found. We run `zsh -ilc 'echo $PATH'` **once** (interactive login → sources
  `.zshrc`) and inject the result into every spawn's environment. If "command not
  found" appears for npm/pnpm, this is why.

### Log throughput — `ProcessManager`
- A chatty dev-server emits far faster than SwiftUI redraws. Lines are **coalesced
  into `pendingLines` and flushed to `tasks` on a ~50ms cadence**, not per-line.
  Keep appends going through the buffer; don't write `tasks[key].logs` directly in
  hot paths.
- `tasks` is `[key: RunningTask]`, key = `"<projectPath>::<script>"`
  (`ProcessManager.key`). `restartByKey`/`dismiss` operate on that key.

### Global console — `LogConsoleView` / `ConsoleController`
- There is **one** console for the whole app, pinned to the bottom of the detail
  panel, that tabs between **every** launched task across all projects — not a
  per-project view. `ConsoleController.shared` holds `activeTaskID` (which tab) and
  `isExpanded`; launching a script or clicking a tab calls `focus(id)`.
- `ConsoleTextView` renders the whole buffer as **one `NSTextView`** so selection,
  ⌘A, and copy span lines (a stack of per-line SwiftUI `Text`s can't be
  drag-selected). New lines are appended incrementally; a font change or task switch
  forces a full rebuild. Coloring/links come from `ConsoleHighlight`, which caches
  attributed lines by `LogLine.seq` so a chatty server doesn't re-style every flush.

### Run history & recommendations — `RunHistoryStore` / `RunStats`
- `ProcessManager` feeds it `recordStart` on launch and `recordEnd` (with measured
  duration) on exit. It denormalises project name/path/PM so a recommendation stays
  runnable after a rescan, without depending on `ProjectStore`.
- The Dashboard's "Recommended" comes from `recommendations(excluding:limit:)`: a
  script qualifies once it's `isFrequent` (≥3 launches) or `isLongRunning` (avg/max
  ≥60s), ranked by a log-scaled score. Tunables live in `RunStat.Recommend`. The
  "Running now" section is excluded so the two never duplicate.

### Menu bar & app lifecycle — `StatusBarController` / `AppDelegate`
- The menu-bar item hosts SwiftUI inside a native `NSMenu` via an
  `NSHostingView` subclass that overrides `allowsVibrancy` → the content **fuses
  into** the menu glass instead of compositing opaquely on top. `menuNeedsUpdate`
  pins `menu.appearance` to `NSApp.effectiveAppearance` and re-measures height.
- Three prefs reshape lifecycle: **Show Dock icon** toggles `.regular`/`.accessory`
  activation policy live; **Show menu-bar icon** adds/removes the status item live;
  **Run in background** makes `MainWindowCloseGuard` hide (`orderOut`) the window on
  close instead of tearing it down, keeping the app alive. Quit still honours
  `terminateProcessesOnQuit` + `confirmQuitWithRunningTasks`.

### SwiftTerm pty PoC — `TerminalConsoleView` / `ExpoProbe`
- `TerminalConsoleView` runs a script inside a **real pseudo-terminal** via
  SwiftTerm's `LocalProcessTerminalView` (forkpty + login_tty gives the child its
  own controlling tty — needed for interactive CLIs like expo/metro that otherwise
  freeze under `swift run`). Termination is still a **group kill** `kill(-shellPid)`.
  It's a proof-of-concept; the default console is still the pipe-based `LogConsoleView`.
- `ExpoProbe` is a **headless** build of that same pty stack (`swift run ExpoProbe
  <dir> [command] [keys]`) for diagnosing whether an interactive CLI renders its menu
  and whether group-kill leaves orphans. Not shipped in the app.

### Package-manager detection — `PackageScanner`
- Detected by **walking up** from the package dir to find a lockfile (monorepos
  share one at the root). `"packageManager"` field in package.json wins if present.
  Per-package manual override lives in `ProjectStore` and persists.
- Scanner **skips** `node_modules`, `.git`, `dist`, `build`, `.next`, etc., and
  **omits packages with no scripts** (except the scanned root). Runs off the main
  actor via `Task.detached`; returns `Sendable` values.

### Dependency updates — `DependencyChecker`
- `npm outdated --json` and `pnpm outdated --format json` both emit an **object
  keyed by package name** (parsed by `parseObject`). **yarn classic** emits
  newline-delimited JSON with a `table` record (`parseYarn`). **bun has no stable
  JSON** — it falls back to a friendly failure message.
- `npm/pnpm outdated` **exit non-zero when updates exist** — ignore the exit code,
  rely on parsing. Empty output = up to date.

### Visual design — this is a deliberately styled app, keep it intentional
- **Glassmorphism + warm gradient.** Tokens in `Design/Theme.swift` (`Theme.*`);
  use the `.glass(...)` modifier for surfaces. Don't hardcode palette values in views.
- **True window transparency:** `WindowEffects.swift` has `VisualEffectView`
  (behind-window blur) + `WindowConfigurator` (sets `window.isOpaque = false`,
  clear background). `AppBackground` paints translucent tints **over** the blur, so
  the desktop shows through. Keep base/overlay opacities low or transparency breaks.
- **Concentric corner radius (subtle but matters):** the floating detail panel in
  `ContentView` is inset 10px on all sides; its corner radius must be roughly
  `windowCornerRadius − inset` so the curves stay parallel to the window. It's set
  to **10**. Don't bump it back up to ~18 — the corners "bulge" and look wrong.
- Every interactive element has explicit hover/active states (`@State hovering`).
  Match that when adding rows/buttons.

### Persistence
- All files live under `~/Library/Application Support/PackPilot/`, resolved via
  `AppSupport.directory()`. On first touch it **migrates the pre-rename `PUI/`
  folder** across (idempotent — whichever store runs first does it), so existing
  scan roots/settings survive the rename. Route new files through `AppSupport`.
- `config.json` — scan roots, manual paths, PM overrides (`ProjectStore`).
- `settings.json` — preferences (`SettingsStore`).
- `run-history.json` — per-script launch counts & durations (`RunHistoryStore`),
  stored as a sorted array so the file stays diff-friendly.
- `PersistedSettings` makes newly-added fields **optional** so older files decode.
  Follow that pattern when adding settings (recent additions: `showDockIcon`,
  `showStatusBarIcon`, `runInBackground`, `appearance`).

## Conventions

- Prefer `struct` + `let`; value types are `Sendable`. `class` only for the
  `@MainActor` stores and `ProcessRunner` (identity/reference needed).
- Small focused files. Views compose private subviews in the same file.
- Naming: `PascalCase` types/views, `camelCase` members, `is/has` booleans.
- After edits: `swift build` (must be clean), then relaunch to verify visually.
- The user cares a lot about UI polish and iterates on pixel details — when a
  change is visual, rebuild and relaunch so they can see it immediately.
