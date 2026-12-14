# Contributing

Bug reports, translations, documentation and pull requests are welcome. Keep each change focused and explain the observed behavior and expected result.

Use Lua 5.1-compatible syntax. Keep each addon independently usable. Add runtime files to the corresponding TOCs. Shared files have one source and an entry in each TOC that uses them. Put UI strings in `Localization.lua` and collector strings in `CaptureLocale.lua`. Update all eleven locales together and keep their keys sorted. Include a short note in the shared CHANGELOG.md under Unreleased.

Before submitting, run `luacheck --no-color -q .`, `python3 scripts/check_lua_upvalues.py .`, `python3 scripts/validate_project.py` and `python3 scripts/validate_archive.py --build dev-local .release/LuaWorkbench-dev-local.zip`. Report which game clients and addon combinations you tested in game.

Do not include credentials, personal paths, SavedVariables, local build scripts or generated release output. Preserve bundled library notices. Contributions to original project code are accepted under the MIT license in LICENSE. Third-party libraries retain their respective terms.
