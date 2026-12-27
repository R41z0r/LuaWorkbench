# LuaWorkbench

![LuaWorkbench](Artwork/Logo.png)

LuaWorkbench is a Lua editor for World of Warcraft. Write and run code in-game, save snippets for later, and keep them organized in folders. It works on its own and does not require another addon.

The editor includes syntax highlighting, code search, and a separate output panel for printed messages, return values and errors. You can also search through all your saved snippets, including their code.

- Run code with the Play button, **Ctrl+Enter**, or **F5**.
- Check the character count next to the line and column. Each Unicode code point and each line break counts once.
- Use the bottom-right language menu to choose **Automatic**, **Lua** or **Macro**. Automatic recognizes a leading `/` or `#` after whitespace. The choice is saved with each script.
- For a macro, Play opens the builder with the original lines intact. For Lua, use **Macroify Code** beside **{}** to prepare a compact `/run` line. Selecting **Macro** and pressing Play also converts plain Lua into a compact `/run` command. Start with an empty script to build a new macro. The format button and its arrow only appear in Lua mode. Hide the arrow under **Options → Editor → Show macro menu**.
- Type a command prefix and press Tab, or use the builder’s command, condition, spellbook and template menus. Search the spellbook by name or spell ID. Click a result or drag a spell into the text area to insert it at the caret. The builder checks basic syntax and the 255-character limit. WoW determines which actions can run. **Run macro** attempts the displayed command outside combat and can have real effects. Normal print output goes to chat.
- **Apply to editor** updates the current macro draft. From Lua, **New script** keeps the original code and opens a separate draft. To create a WoW macro, check **Save macro**, enter an unused name, choose Account or Character and click **Create macro**. Existing macros are never overwritten.
- Save with **Ctrl+S**, recover drafts after a reload, or return to the last saved version.
- Run saved scripts at startup, login or on a WoW event you choose. In **Script Settings → Custom events**, enter a unit event such as `UNIT_SPELLCAST_START` and optional units such as `player, target`. The shortcut buttons append units. Use `party*` for `party1` through `party4`, `raid*` for all 40 raid slots, or combine ranges like `player, raid5-10`. Slots can be empty. Leave the unit field blank to listen without a filter. Use the gear beside an existing event to change its filter.
- Adjust fonts, indentation, bracket completion and the output limit in Options.
- Resize the window, give the code editor more space, or minimize it while you play.

Open it with `/lua`, `/le`, `/luaeditor` or `/luaworkbench`. The **?** button lists the shortcuts and explains the available options.

Supports Retail, Forever and TBC, with translations for all 11 WoW languages.

**Please keep in mind:** This runs real Lua code in your game. Only run scripts you trust. An infinite loop can freeze the game. Automatic runs are off by default. Enable startup, login or a custom WoW event for each script; only its saved code will run.

LuaWorkbench's own code is MIT-licensed. Bundled libraries keep their original licenses and notices. The repository is private during initial development; contributions and translations will be welcome when it opens.

## Installation

Extract the shared ZIP directly into `Interface/AddOns` and restart the game. Retail, Forever and TBC use the same package. Enable the components you want in the AddOns list.

| Folder | Purpose | Account-wide storage |
| --- | --- | --- |
| `!!!LuaWorkbench` | Editor, scripts, console and debugger | `LuaWorkbenchDB` |
| `!!!LuaWorkbench_Capture` | Collect errors on clients that support the native error event | `LuaWorkbenchCaptureDB` |
| `!!!LuaWorkbench_Diagnostics` | View errors from Capture or !BugGrabber, review history and monitor blocked actions | `LuaWorkbenchDiagnosticsDB` |

The three folders sit side by side. The editor can run independently. Draft recovery is enabled by default and can be disabled in Options. Automatic runs are opt-in for each script and use the last saved code.

## Error reports

Filter reports by session, addon, type and search text. The type menu counts distinct reports before applying the type selection. Select several types to show any of them, or choose All types to reset. Reports without a recognizable type are listed as Unknown. Click outside the menu to close it.

Login, reload and incoming errors leave chat quiet. If a module fails, a brief on-screen warning points to the recovery commands. Status and report commands print to local chat on request.

Open Diagnostics with `/lwdiag`, change settings with `/lwdiag options` or view blocked actions with `/lwdiag blocks`. With both interfaces enabled, left-click the minimap button for the editor and right-click for errors. With Diagnostics alone, right-click opens its options. The editor keeps its own script errors even when Diagnostics is disabled.

On upgrade, load the editor and Diagnostics together once to transfer settings and history. Capture waits for the previous setting or an explicit choice on its first run. On supported clients, use `/lwerrors status`, `/lwerrors on`, `/lwerrors auto` or `/lwerrors off`. Automatic mode defers to BugSack. When starting Capture without a previous decision, use `/lwerrors on` for the current session’s reports and `/lwerrors save on` to keep completed sessions. Use `/lwerrors save off` to stop archiving. Use `/lwerrors list` or `/lwerrors latest` to read reports in chat without Diagnostics.

Diagnostics prefers active Capture over !BugGrabber. Saved reports can include stacks and local variables. At logout or reload, Capture passes the completed session to a working Diagnostics installation. You can then disable Capture and still review the session in Diagnostics. If the handoff fails or Diagnostics is disabled, Capture keeps the session until a successful import. The history holds up to ten sessions. On clients without native capture support, Diagnostics can still use !BugGrabber and previously imported history.

If the viewer fails, use `/lwdiag status` to check availability and `/lwdiag list` to list archived sessions. `/lwdiag latest` prints the latest archived report, including any saved stack and local variables, in local chat. For example, `/lwdiag latest 2 3` reads report 3 from session 2. Use `/lwerrors latest` for current errors and reports still held by Capture. If Capture detects a damaged database, it keeps collecting in memory according to the available settings and skips archiving that session. The original database is left untouched.

## Countdown for scripts

`editor:Countdown(options)` displays a shrinking bar and the remaining seconds above the output log. The countdown continues while the workspace is hidden and follows the output when you detach or dock it. One countdown can run at a time.

```lua
local countdown = editor:Countdown({
    label = "Waiting for a bag update",
    seconds = 15,
    onTimeout = function() print("Time is up") end,
    onCancel = function() print("Stopped") end,
})
```

Provide a label and a positive duration in seconds. Use `countdown:SetLabel(text)` to update the instruction, `countdown:Finish()` to dismiss the countdown after a result, or `countdown:Cancel()` to stop it via the optional `onCancel` callback. The **Stop** button appears when you supply `onCancel`. Put your event and timer cleanup in the callbacks or in your script’s own completion handler.

## Development

```sh
luacheck --no-color -q .
python3 scripts/check_lua_upvalues.py .
python3 scripts/validate_project.py
python3 scripts/validate_archive.py --build dev-local .release/LuaWorkbench-dev-local.zip
```

`Localization.lua` and `CaptureLocale.lua` each contain eleven translations. When adding or changing text, update every locale in the same change. The checks verify matching keys and alphabetical ordering. See [CONTRIBUTING.md](CONTRIBUTING.md).

Static checks do not replace in-game testing on each supported client.

## Local deployment

```sh
python3 scripts/deploy.py --flavor forever --target "$WOW_ADDONS_DIR"
```

Set `WOW_ADDONS_DIR` to your client’s existing `Interface/AddOns` directory. Use `retail`, `forever`, `tbc` or `xptr` for the flavor. The script installs all three folders, verifies their files against the checkout and leaves SavedVariables intact. The source checkout keeps shared files in one place, so use the deployment script or extract a built ZIP.

## Releases and licenses

See [RELEASING.md](docs/RELEASING.md) for the shared changelog and tag-driven uploads to CurseForge and Wago. No release is published by a regular branch push.

Original code and artwork use [MIT](LICENSE), attributed to LuaWorkbench contributors. [THIRD_PARTY.md](THIRD_PARTY.md) records the separate terms for bundled libraries.
