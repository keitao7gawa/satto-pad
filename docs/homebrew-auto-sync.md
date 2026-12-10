# Homebrew Tap Auto-Sync

The release workflow (`.github/workflows/release.yml`) can optionally update
`keitao7gawa/homebrew-satto-pad/Casks/satto-pad.rb` to match a release it has
just published. The Tap step is disabled by default and is not part of normal
publishing.

## Explicit approval gates

The Tap sync has no independent trigger and does not run on pushes, tags, or a
scheduled workflow. A maintainer must approve all of the following on the same
manual dispatch:

1. Dispatch **Release DMG** on `main`; the workflow has no other entry point.
2. Enter exactly `PUBLISH` in the required `confirm` input.
3. Enable the optional boolean `sync_homebrew` input. It defaults to `false`,
   so the default dispatch leaves the Tap untouched and uses no Tap
   credentials.

The existing publishing guard (`github.ref == 'refs/heads/main' &&
inputs.confirm == 'PUBLISH'`) is unchanged. The `release` job still depends on
Verification from the same commit; the Tap step runs only after the GitHub
Release publication step has succeeded, and only when `sync_homebrew` is
enabled. Enabling it does not bypass Verification or publishing guards.

## One-time credential setup

1. Create a **fine-grained personal access token** in GitHub Settings →
   Developer settings → Personal access tokens → Fine-grained tokens.
2. Resource owner: `keitao7gawa`. Limit repository access to **only**
   `homebrew-satto-pad`.
3. Grant **Contents: Read and write** permission. Keep all other permissions
   minimal. If the tap's `main` branch is protected, the token owner must be
   allowed to update it (or change the sync to create a PR instead).
4. In `keitao7gawa/satto-pad` → Settings → Secrets and variables → Actions,
   create a repository secret named **`HOMEBREW_TAP_TOKEN`** containing the
   token. Do not commit the token.
5. Merge the workflow and documentation changes into `main`.

The workflow exposes `HOMEBREW_TAP_TOKEN` only as the `GH_TOKEN` environment
variable of the Tap step. Checkout, build, DMG creation, release publication,
and Verification do not receive it.

## Release behavior

- A manual dispatch on `main` with `confirm` = `PUBLISH` resolves the next patch
  version, builds the app and DMG, and publishes the public GitHub Release.
- Only after that publication step succeeds, and only when `sync_homebrew` is
  enabled, `scripts/update-homebrew-cask.sh` runs against the DMG built in the
  same job (`build/release/SattoPad.dmg`) — never a local or previously
  downloaded artifact.
- The script recalculates the SHA-256 of that actual CI-built DMG. It does not
  accept a SHA from the dispatch inputs. It also confirms the published release
  for the tag contains a `SattoPad.dmg` asset before writing the Cask's
  `version` and `sha256` in the existing URL format.
- Reruns against an unchanged Cask are idempotent and skip the write.
- The sync is not a separate workflow job and has no Tap-only dispatch path.

## Failure isolation and recovery

If the Tap step fails, the GitHub Release and tag remain published; the DMG
publication is not rolled back, and the app release is still usable. The failed
job is visible in the same Actions run.

Do **not** use **Re-run jobs** on the **Release DMG** run to retry the Tap.
That reruns version resolution: the tag just published already exists, so the
workflow would compute and attempt a new patch release. Recover the already
published version instead, without triggering a new release:

1. From the published GitHub Release for that version, download
   `SattoPad.dmg`.
2. Compute its checksum locally:
   `shasum -a 256 SattoPad.dmg`.
3. Update `keitao7gawa/homebrew-satto-pad/Casks/satto-pad.rb` directly with the
   validated local template below, substituting the release version and the
   recomputed checksum.
4. Commit the Cask change to the tap and verify it with `brew update` and
   `brew info --cask keitao7gawa/satto-pad/satto-pad`.

This manual path reuses only the published artifact and the same Cask format,
so no new release, tag, or workflow dispatch is needed. If the failure was an
expired or under-scoped token, repair the `HOMEBREW_TAP_TOKEN` secret for future
releases, but still repair the current Cask manually rather than rerunning the
release job.

## Fallback validated local Cask template

Use this exact structure, matching what the synchronization script writes. Do
not reformat unrelated fields.

```ruby
cask "satto-pad" do
  version "X.Y.Z"
  sha256 "<64 hexadecimal characters from shasum -a 256 SattoPad.dmg>"

  url "https://github.com/keitao7gawa/satto-pad/releases/download/v#{version}/SattoPad.dmg"
  name "Satto Pad"
  desc "A memo application specialized for quick viewing (satto)"
  homepage "https://github.com/keitao7gawa/satto-pad"

  app "SattoPad.app"
end
```

`X.Y.Z` must be the version of the published release whose `SattoPad.dmg` was
hashed; do not use a stale checksum from another build or release.

## Validate after a release

1. Verify GitHub Actions succeeded for **Release DMG**.
2. Verify the new GitHub Release contains `SattoPad.dmg`.
3. If `sync_homebrew` was enabled, inspect
   `homebrew-satto-pad/Casks/satto-pad.rb`: its version should match the release
   and its SHA-256 should equal `shasum -a 256 SattoPad.dmg` on the release
   asset.
4. On a Mac with Homebrew, run `brew update` and
   `brew info --cask keitao7gawa/satto-pad/satto-pad`; optionally perform an
   install or upgrade test with a disposable setup.

## Caveats

- This automation does not backfill releases published before the Tap sync was
  enabled or repaired.
- This flow updates the tap directly (no pull request) and requires the tap's
  branch policy to allow the token.
- Existing app releases are unsigned. Signing and notarization are separate
  work.
