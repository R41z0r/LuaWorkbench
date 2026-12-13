# Changelog

## [Unreleased]

## [1.5.0] - 2026-12-13

### Added

- View addon errors through optional !BugGrabber integration as an alternative to BugSack.
- Search errors, filter by addon and see addon icons and color-coded error details.
- Keep the last 10 sessions with addon errors, including timestamps and separate occurrence counts for each session.
- Choose whether to play an error sound or open the error viewer automatically. The minimap icon highlights unread errors.
- Set WoW's taint logging level from the toolbar.
- Enable the Block Monitor to track blocked and forbidden addon actions independently of taint logging.

### Changed

- Move the error viewer into a separate, resizable window that stays open independently of the editor.

## [1.4.1] - 2026-12-13

### Fixed

- Fix a brief freeze when first opening LuaWorkbench after login or a UI reload.
- Reduce CPU usage while the editor is open.

## [1.4.0] - 2026-12-11

### Added

- Show a countdown bar with remaining seconds above the output log for scripts using `editor:Countdown()`. Scripts can provide a Stop action to cancel timers and remove event handlers.
- Explain the countdown API in the in-game help and provide a copyable Lua example.

### Changed

- Add output retention options of 10,000, 25,000, 50,000, and 100,000 lines. These options allow 64 bytes per configured line across the entire output buffer, up to 6.4 MB at 100,000 lines. The oldest lines are removed when either limit is reached.

## [1.2.5] - 2026-12-07

### Fixed

- Fix Up and Down arrow keys in the code editor so the caret moves one visible row at a time, including on wrapped lines and lines with UTF-8 characters. Moving through a shorter line preserves the preferred column until the caret moves horizontally. Thanks to woodyednin for the original fix ([#2](https://github.com/R41z0r/LuaWorkbench/pull/2)).

## [1.2.4] - 2026-11-17

### Fixed

- Refresh typed and deleted code even during repeated native cursor/layout updates.
- Keep the editor caret and current-line highlight aligned with visible code across window heights and wrapped lines.
- Preserve literal pipes and color codes through code entry, paste, selection, saving and execution without rewriting Lua strings.
- Keep syntax colors when resizing the editor reveals more text than fits in one syntax overlay.
- Show relevant script stack frames in error output while retaining the complete captured stack in session diagnostics.
- Include available global and C_ functions missing from Blizzard’s generated documentation in Knowledge Base searches, with a notice when argument and return documentation is unavailable.

## [1.2.3] - 2026-11-14

### Fixed

- Keep detached output windows above editor text and controls.
- Align syntax text and wrapped line numbers with the editor's line spacing at small font sizes.

## [1.2.2] - 2026-10-25

### Changed

- Add WoW Retail 12.1.7 to the supported interface versions.

## [1.2.1] - 2026-10-13

### Fixed

- Show all table entries in dumps instead of skipping entries after the first 30, and retain large dumps in Output.

## [1.2.0] - 2026-10-12

### Added

- Optional IntelliSense with keyboard navigation, Enter/Tab acceptance and parameter hints that remain visible while entering arguments. Request suggestions with Ctrl+Space without interrupting normal cursor navigation.
- Complete documented Blizzard APIs and enums, local variables, table members and functions, namespace aliases, and members and parameters from saved `requireHelper` modules.
- Move lines or selected blocks with Alt+Up/Down and duplicate them with Alt+Shift+Up/Down.
- Copy or cut the current line with native clipboard shortcuts when nothing is selected, and paste copied lines above the current line.
- Native macOS shortcuts: Command for editor actions and line/document navigation, Option for word navigation and line actions, and Shift to extend selections. Modified Backspace supports character, word and line deletion.

### Changed

- Typing an automatically inserted closing quote or bracket advances past it instead of inserting a duplicate.
- Use Shift+F12 to return from a definition jump, keeping Option+Arrow available for text navigation.

### Fixed

- Large scripts remain fully visible with consistent syntax colors and smoother typing and scrolling.
- Greatly reduce freezes when pasting large scripts into the editor.
- Keep the code editor focused when running a script with F5.
- Keep breakpoints aligned when inserting or joining lines, including blank lines and automatic indentation.
- Limit very large debug terminal outputs to prevent excessive processing and memory use.

## [1.1.0] - 2026-10-11

### Added

- Explore Blizzard API documentation in a searchable Knowledge Base, including functions, methods, objects, structures, enums, events and callbacks. Filter by category, follow type references and return with Back.
- View API signatures, arguments, returns, default values and documented restrictions in code hover tooltips. Use F12 to open API documentation and customize API syntax colors.
- Inspect UI elements with LuaWorkbench’s frame picker and Object Inspector. Browse colored fields and values, search expanded branches, navigate to parents and back, copy access paths or insert references into code. Supported secret values use native hover tooltips.
- Open debugger variables in the Object Inspector and access Blizzard’s Table Inspector from the toolbar.
- Clear search fields with one click in the script list, code search, text snippets and Knowledge Base.

### Changed

- Reduce editor activity while idle and refresh large debug terminal dumps more efficiently.
- Debug variable tooltips use wider previews sized to their contents.

### Fixed

- Code hover targets stay aligned with text across long scripts, wrapping and scrolling.

## [1.0.0] - 2026-10-11

### Initial release

- Write and run Lua in WoW with syntax highlighting, code formatting, bracket completion, configurable indentation, customizable fonts and colors, and definition navigation.
- Organize saved scripts in folders, search your code, reuse text snippets, save all edited scripts, and recover unfinished drafts.
- Share functions and data through named helper modules with `requireHelper()`.
- Run saved scripts automatically at addon startup, login or selected WoW events. Automatic execution is off by default.
- Debug scripts, helpers and supported inline event handlers with persistent breakpoints, Step Over, Step Into, Continue and Stop. Supported events queue while execution is paused and WoW keeps running.
- Inspect variables and nested tables in hover tooltips and the variable panel. Evaluate expressions and change accessible variables in the debug terminal, with command history and autoscroll. Secret values follow WoW's display restrictions.
- Schedule debugging of saved code at addon startup or login, once or on every login/reload. Code is read-only during debugging by default, with an option to allow editing and a passive breakpoint notice while minimized.
- Inspect print, dump, return values and errors in a resizable output panel. Numbered dump arguments preserve nil positions; output can be embedded, detached or docked, with copy, clear, autoscroll and configurable history.
- Adjust the workspace with resizable windows, fullscreen, saved placement, optional screen clamping and multiline output previews while minimized.
- Access categorized help, keyboard shortcuts, session error history, Blizzard Frame Stack and Event Trace from the workspace.
- One shared download supports Retail, Forever and TBC, with a localized interface in all eleven WoW languages.
