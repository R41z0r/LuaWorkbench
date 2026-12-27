# Contributing

Bug reports, translations, documentation and pull requests are welcome. Keep each change focused and explain the observed behavior and expected result.

Use Lua 5.1-compatible syntax. Keep each addon independently usable. Add runtime files to the corresponding TOCs. Shared files have one source and an entry in each TOC that uses them. Put UI strings in `Localization.lua` and collector strings in `CaptureLocale.lua`. Update all eleven locales together and keep their keys sorted. Include a short note in the shared CHANGELOG.md under Unreleased.

## Validation

Install Python 3, Lua 5.1 (including luac) and Luacheck 1.2.0. Run `python3 scripts/check_changes.py` from the checkout root. The command prefers `luac5.1` and falls back to `luac`. Pass `--luac /path/to/luac` to select a compiler. CI always uses Lua 5.1.

To enable the local pre-commit hook in a trusted clone, review the hook and scripts, check for existing hooks, then run `git config --local core.hooksPath .githooks`. This replaces the hook directory for this clone. Run `git config --local --unset core.hooksPath` to return to the default if no previous local setting existed. Hooks and validation scripts execute code from the checkout. Review external contributions before running them locally.

Run `python3 scripts/check_changes.py --staged` to test the Git index. The hook checks whitespace and validates a temporary copy of staged files, including all tracked Lua, manifests, locales and the shared ZIP. Changes limited to README.md, CONTRIBUTING.md, Artwork/README.md and Markdown under docs/ only need the whitespace check. Release notes and bundled notices still get full validation.

GitHub tests the proposed merge as `validate` for pull requests, including forks. Branch pushes check whitespace first. If a PR is open, they wait up to 40 seconds for full validation of the same commit and base revision to start or pass. Otherwise the branch runs its own checks. Report which game clients and addon combinations you tested in game.

Do not include credentials, personal paths, SavedVariables, local build scripts or generated release output. Preserve bundled library notices. Contributions to original project code are accepted under the MIT license in LICENSE. Third-party libraries retain their respective terms.
