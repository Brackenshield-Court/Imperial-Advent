# Releasing Imperial Advent

The `.github/workflows/release.yml` workflow builds Linux x86_64 (targeting Fedora 44) and Windows x86_64 releases with Godot 4.4.1-stable. It runs only when a `v*` tag is pushed or when it is started manually. Branch pushes and pull requests do not start it.

## Who starts releases

This workflow is meant to be started only by the repository owner, by pushing a `v*` tag or by dispatching it manually. A run started by any other account is not covered by that authorization. The repository owner should add an active tag ruleset for `v*` that restricts creating, moving, and deleting these tags, and configure its bypass permissions so that only the repository owner can bypass it. The `main` branch should likewise be protected so that only reviewed changes reach it.

## Cut a release

Merge the changes into `main`, update the local checkout, and make sure the tests pass:

```bash
git switch main
git pull --ff-only origin main
./tests/check.sh
```

The primary way to cut a release is to publish it from the GitHub web UI:

1. Open the repository's **Releases** page and select **Draft a new release**.
2. In the tag box, enter a new tag such as `v0.1.0`, and choose **Create new tag**.
3. Set the target to `main`.
4. Add a title and notes if wanted, then select **Publish release**.

Publishing creates the tag, and that tag push starts the workflow. The workflow builds the tagged commit and attaches the release files to the release that was just published. It does not change the release title or notes.

Draft releases are not supported. Saving a draft does not create a tag, so it does not start the workflow, and the workflow does not look for or fill draft releases. Select **Publish release** to create the tag and start a build. If a draft already uses the same tag, the workflow's attempt to create a release fails.

The tag must be `v` followed directly by the version, for example `v0.1.0`. The first release used the tag `v.0.1.0`, with an extra dot after the `v`; the workflow accepts that tag, but new tags should not include the extra dot.

The same workflow also starts when a `v*` tag is pushed from a terminal:

```bash
git tag v0.1.0 && git push origin v0.1.0
```

Use `v` followed by letters, digits, dots, underscores, or hyphens. A tag containing a hyphen, such as `v0.2.0-rc.1`, creates a prerelease. A tag pushed without a release causes the workflow to create the release, with a generated title and notes.

To run the workflow manually, open **Actions**, select **Build and Publish Game Release**, choose **Run workflow**, select the `main` branch, and enter the tag. The workflow must be on the default branch for GitHub to show the manual run option. Manual runs started from any other branch or tag fail. Manual runs also publish a GitHub Release.

- If the entered tag already exists, the workflow builds that tag.
- If the entered tag does not exist, the workflow builds the `main` commit from which the run started and creates the new tag at the built commit when it publishes the release.

Every release, whether started manually or by pushing a tag, must build a commit that is reachable from `origin/main`. The workflow fetches full history and checks this with `git merge-base --is-ancestor`. The publish job checks it again before publishing, and also confirms that an existing tag still points to the commit that was built.

If a release for the tag already exists and has no assets, the workflow attaches the three release files to it. This applies on a tag push and on a manual run, and it covers a release published from the web UI, which exists before the workflow finishes. The upload does not use `--clobber`, so if an asset with the same name appears between the check and the upload, the upload fails instead of replacing it. The release title and notes are left unchanged. After uploading to an empty release, the workflow reads the release again and fails unless its assets are exactly the three expected files: the Linux archive, the Windows archive, and `SHA256SUMS.txt`.

Filling an empty release is not atomic. If one of the three uploads fails partway, the release can keep some of the files, and a later run fails because the release already has assets. The workflow does not delete anything automatically. To recover, start a manual run from `main` for the same tag with **overwrite** enabled, then verify the downloaded files against `SHA256SUMS.txt`. Overwriting replaces only assets with the same names. If the final asset check failed because the release has an extra file, remove that extra file from the release as well.

If a release for the tag already exists and has any assets, the workflow fails by default. To replace its matching assets, start a manual run from `main` and enable **overwrite**, which defaults to false. A run started by pushing a tag never replaces assets on a release that already has them. Overwriting leaves the release title and notes unchanged. It is not atomic: if an upload fails partway, the release can contain a mix of old and new files, and `SHA256SUMS.txt` may not match. Rebuilding can produce different checksums. Avoid re-releasing a published version when possible; use a new version for fixes.

If the existing release is immutable, the workflow fails without changing it. Use a new version.

The workflow creates a new release only when the release lookup for the tag returns HTTP status 404, read from the HTTP response status line. Any other lookup error fails the workflow without creating or changing a release.

The workflow has three jobs:

1. **build** runs the tests, exports, and packages the game. It has only `contents: read` and stores the files as a workflow artifact.
2. **attest** downloads and verifies those files and creates a signed build provenance attestation for the two archives. Only this job has `id-token: write` and `attestations: write`.
3. **publish** runs after both jobs succeed, downloads the files again, and verifies `SHA256SUMS.txt`. It is the only job with `contents: write`, and it publishes the GitHub Release.

## Release files

| File | Contents |
| --- | --- |
| `ImperialAdvent-<tag>-linux-x86_64.tar.gz` | `ImperialAdvent.x86_64`, `ImperialAdvent.pck`, and `LICENSE` for Linux x86_64 |
| `ImperialAdvent-<tag>-windows-x86_64.zip` | `ImperialAdvent.exe`, `ImperialAdvent.pck`, and `LICENSE` for Windows x86_64 |
| `SHA256SUMS.txt` | SHA-256 checksums of the two archives |

Each archive stores its files in a directory named after the archive. Keep the executable and `ImperialAdvent.pck` together. All three release files are attached to the GitHub Release and also uploaded as a workflow artifact.

The export presets are in `export_presets.cfg`. Both include the JSON files in `content/` and exclude `tests/`, `tools/`, `docs/`, and `.github/`.

To verify a release, download both archives and `SHA256SUMS.txt` into the same directory and run:

```bash
sha256sum -c SHA256SUMS.txt
```

If only one archive was downloaded, compare its `sha256sum` output with the matching line in `SHA256SUMS.txt`. On Windows PowerShell, use:

```powershell
Get-FileHash .\ImperialAdvent-vX.Y.Z-windows-x86_64.zip -Algorithm SHA256
```

The two archives also have signed build provenance attestations. With the GitHub CLI, verify each downloaded archive:

```bash
gh attestation verify ImperialAdvent-vX.Y.Z-linux-x86_64.tar.gz \
  --repo Brackenshield-Court/Imperial-Advent \
  --signer-workflow Brackenshield-Court/Imperial-Advent/.github/workflows/release.yml

gh attestation verify ImperialAdvent-vX.Y.Z-windows-x86_64.zip \
  --repo Brackenshield-Court/Imperial-Advent \
  --signer-workflow Brackenshield-Court/Imperial-Advent/.github/workflows/release.yml
```

The attestation records the ref and commit that started the workflow. For a tag push, this is the pushed tag. For a manual run, this is `main`. If a manual run builds an older existing tag, the attestation therefore names the `main` commit used to start the workflow, not necessarily the tagged commit that was built. The build job's summary shows the commit that was built, and the Git tag identifies the released source. `SHA256SUMS.txt` itself is not attested; verify the archives directly. Attestations confirm where a file was built; they do not code-sign the Windows executable.

## Run on Fedora 44

Download the Linux archive from the GitHub Release page; the tar archive preserves the executable permission. Replace `vX.Y.Z` with the release tag.

```bash
tar -xzf ImperialAdvent-vX.Y.Z-linux-x86_64.tar.gz
cd ImperialAdvent-vX.Y.Z-linux-x86_64
chmod +x ImperialAdvent.x86_64
./ImperialAdvent.x86_64
```

The game uses Godot's default Forward+ renderer, which uses Vulkan on Linux, so a GPU and driver with Vulkan support are recommended. If Vulkan is unavailable, Godot 4.4 falls back to the Compatibility renderer, which uses OpenGL 3.3. To start the Compatibility renderer directly:

```bash
./ImperialAdvent.x86_64 --rendering-method gl_compatibility
```

## Run on Windows

Extract the entire Windows ZIP archive and run `ImperialAdvent.exe`. The Windows build is not code-signed, so Windows SmartScreen will show a warning. Check the archive's checksum first. If you trust the download, select **More info**, then **Run anyway**.

## Supply-chain record

### Godot 4.4.1-stable

| File | Source | SHA-512 |
| --- | --- | --- |
| `Godot_v4.4.1-stable_linux.x86_64.zip` | https://github.com/godotengine/godot/releases/download/4.4.1-stable/Godot_v4.4.1-stable_linux.x86_64.zip | `ef4e76880a514257175544952c61191106fdef3095b909bafed9fcbeb230c3e5533920a0f3012882dd4bbde83028a67549825794e2d2c3cf76eba7918b71370e` |
| `Godot_v4.4.1-stable_export_templates.tpz` | https://github.com/godotengine/godot/releases/download/4.4.1-stable/Godot_v4.4.1-stable_export_templates.tpz | `8f461c7d6e91a0fbabfc95b1e4ca70ff1732c6f2920956a16b086ec2a85b5f7e238baf4dbce60dcc5630fae3bcb9a1fa2ae2027b92cb495c02d082705715e441` |

The checksums come from [SHA512-SUMS.txt](https://github.com/godotengine/godot/releases/download/4.4.1-stable/SHA512-SUMS.txt), attached to the [Godot 4.4.1-stable release](https://github.com/godotengine/godot/releases/tag/4.4.1-stable). That release page and its asset list provide `SHA512-SUMS.txt` and a separate checksum for the source tarball, but no signature files for the Linux editor or the export templates. The GitHub API also reports no asset digests for these files. No signature or provenance was verified for them; the workflow relies on the pinned SHA-512 values. It verifies both downloads before extracting either one and fails on a mismatch.

### GitHub Actions

| Action | Version | Commit SHA | Source |
| --- | --- | --- | --- |
| `actions/checkout` | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` | https://github.com/actions/checkout/tree/3d3c42e5aac5ba805825da76410c181273ba90b1 |
| `actions/upload-artifact` | v7.0.2 | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` | https://github.com/actions/upload-artifact/tree/cf430e030ddbb5b0abf93d22962f4752f3646cd9 |
| `actions/download-artifact` | v8.0.2 | `9000827ccba6bdab643e8b6fd33ac0654aef8333` | https://github.com/actions/download-artifact/tree/9000827ccba6bdab643e8b6fd33ac0654aef8333 |
| `actions/attest-build-provenance` | v4.2.2 | `4d101475d8b20a2381f78447822ac1eab6504dd8` | https://github.com/actions/attest-build-provenance/tree/4d101475d8b20a2381f78447822ac1eab6504dd8 |
| `actions/attest` (called by `actions/attest-build-provenance`) | v4.2.1 | `508db95dd578ae2727ebd6217d5ba78e4fbda05d` | https://github.com/actions/attest/tree/508db95dd578ae2727ebd6217d5ba78e4fbda05d |

Each action version tag was resolved to its commit through the GitHub API. GitHub reports valid signatures on the pinned commits of `actions/checkout`, `actions/upload-artifact`, `actions/download-artifact`, `actions/attest-build-provenance`, and the nested `actions/attest`.

`actions/checkout` v7.0.1, `actions/upload-artifact` v7.0.2, and `actions/download-artifact` v8.0.2 run on Node.js 24. They replace versions that targeted the deprecated Node.js 20. `actions/attest-build-provenance` v4.2.2 is a composite action whose nested `actions/attest` v4.2.1 already runs on Node.js 24, so it is unchanged. The release notes for the new versions were checked for breaking changes. `actions/checkout` v7 blocks checking out fork pull requests on `pull_request_target` and `workflow_run`, which this workflow does not use, and `persist-credentials: false` is still supported. `actions/upload-artifact` v7 still archives uploads by default, so the artifact name and layout are unchanged. `actions/download-artifact` v8 fails on a digest mismatch by default, which is stricter than before, and still extracts zipped artifacts. These versions need Actions Runner 2.327.1 or newer; GitHub-hosted runners meet that. Attestations are stored through GitHub's attestations service. For this public repository, signing uses the public Sigstore service, which records the attestation in a public transparency log. No separate signing key is stored in the repository.

### Other runner software

All three jobs run on GitHub-hosted `ubuntu-24.04`. It uses preinstalled tools: Bash, Git, curl, coreutils, unzip, tar, grep, awk, Python 3 (standard library), and GitHub CLI. Their versions follow the runner image and are not individually pinned. The `ubuntu-24.04` runner image and the GitHub CLI (`gh`) preinstalled on it are not pinned to a specific version or digest, and GitHub may update them. `ubuntu-24.04` is a GitHub runner label, not a digest-pinned container image. The workflow does not run any pipe-to-shell installer.

The workflow installs only the version file and the two release templates needed for these builds into `~/.local/share/godot/export_templates/4.4.1.stable/` on the runner. GitHub discards the hosted runner after the job.
