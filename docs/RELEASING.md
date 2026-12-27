# Releases

Pushing a version tag publishes one shared package to CurseForge, Wago and WoWInterface and attaches it to a GitHub release. Do not push release tags until the code and metadata are ready for public distribution.

## Setup

Configure repository Actions secrets `CURSE_API_TOKEN`, `WAGO_API_TOKEN` and `WOWI_API_TOKEN` with access to CurseForge project `1736834` Wago project `EGPaBWN1` and WoWInterface project `27254`. GitHub provides `GITHUB_TOKEN` automatically. Never put token values in source files or local build scripts.

Original project code and artwork use MIT. Bundled libraries retain their own terms; see [THIRD_PARTY.md](../THIRD_PARTY.md). In particular, LibDataBroker provides explicit embedding guidance but no conventional open-source license; the MIT grant does not cover it.

## Preparing a tag

1. Maintain all changes under `[Unreleased]` in `CHANGELOG.md`.
2. Move the changes shipping into a nonempty `## [1.0.0] - YYYY-MM-DD` section. Use the exact tag, without a `v` prefix.
3. Run CI checks locally, commit, then tag and push the reviewed commit. Tags may also use `1.0.0-alpha1`, `1.0.0-beta1`, or `1.0.0-rc1`. Alpha tags produce alpha packages; beta and RC tags produce beta packages.
4. Check the release workflow and the resulting files on all three services. A green source check is not an in-game test.

The preparation script rejects missing, duplicate or empty tag sections and generates identical package and GitHub notes. Each addon has one matching TOC for Retail, Forever and TBC. The editor TOC carries the publisher IDs. All three manifests must agree on interface versions and package version.

The read-only build job validates the sources and creates one ZIP from all three manifests. It stores the ZIP and both sets of notes in the verified-package artifact. Only the publish job has write access and publisher credentials. It verifies the downloaded notes and ZIP against the tag. The pinned packager reads the editor metadata and replaces its flat export with that same ZIP, verifying it again immediately before upload. The ZIP contains sibling folders `!!!LuaWorkbench`, `!!!LuaWorkbench_Capture` and `!!!LuaWorkbench_Diagnostics`. Each includes its own license. Both UI addons include the launcher, libraries, library notices and icon. The editor folder also holds the shared release notes. The validator compares the complete file list and each file’s contents with the checkout.

To check a tagged package locally, substitute the exact changelog version in these commands.

```sh
python3 scripts/prepare_release.py 1.0.0
python3 scripts/validate_archive.py --build 1.0.0 .release/LuaWorkbench-1.0.0.zip
python3 scripts/validate_archive.py 1.0.0 .release/LuaWorkbench-1.0.0.zip
```

Versions beginning with `dev-` omit generated release notes and can be built directly. See the [development instructions](../README.md#development). All publishing services receive the same release ZIP. WoWInterface compatibility labels depend on the versions its API supports.

Uploads to separate services are not transactional. On a failure, inspect which files were already published before retrying; do not move or reuse a published tag. The workflow has no manual upload trigger.

## Local deployment

Use [scripts/deploy.py](../scripts/deploy.py) with an existing client’s `Interface/AddOns` directory as described in the [README](../README.md#local-deployment). Deployment uses the same runtime files as the ZIP. It removes only the two obsolete editor flavor TOCs and leaves SavedVariables intact.
