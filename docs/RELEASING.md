# Releasing Imperial Advent

The `.github/workflows/release.yml` workflow builds Linux x86_64 (targeting Fedora 44) and Windows x86_64 releases with Godot 4.4.1-stable. It runs only when a `v*` tag is pushed or when it is started manually. Branch pushes and pull requests do not start it.

## Cut a release

Merge the changes into `main`, update the local checkout, and make sure the tests pass:

```bash
git switch main
git pull --ff-only origin main
./tests/check.sh
```

Create and push a version tag.

```bash
git tag vX.Y.Z && git push origin vX.Y.Z
```

Replace `vX.Y.Z` with the version, for example `v0.1.0`. Use `v` followed by letters, digits, dots, underscores, or hyphens. A tag containing a hyphen, such as `v0.2.0-rc.1`, creates a prerelease.

To run the workflow manually, open **Actions**, select **Build and Publish Game Release**, choose **Run workflow**, and enter the tag. The workflow must be on the default branch for GitHub to show the manual run option. Manual runs also publish a GitHub Release.

- If the entered tag already exists, the workflow builds that tag, regardless of the branch selected for the manual run.
- If the entered tag does not exist, the workflow builds the selected branch or tag and creates the new tag at the built commit when it publishes the release.

If a release for the tag already exists, the workflow replaces its matching assets and leaves its title and notes unchanged. Rebuilding can produce different checksums. Avoid re-releasing a published version when possible; use a new version for fixes.

## Release files

| File | Contents |
| --- | --- |
| `ImperialAdvent-<tag>-linux-x86_64.tar.gz` | `ImperialAdvent.x86_64`, `ImperialAdvent.pck`, and `LICENSE` for Linux x86_64 |
| `ImperialAdvent-<tag>-windows-x86_64.zip` | `ImperialAdvent.exe`, `ImperialAdvent.pck`, and `LICENSE` for Windows x86_64 |
| `SHA256SUMS.txt` | SHA-256 checksums of the two archives |

Each archive stores its files in a directory named after the archive. Keep the executable and `ImperialAdvent.pck` together. All three release files are attached to the GitHub Release and also uploaded as a workflow artifact.

The export presets are in `export_presets.cfg`. Both include the JSON files in `content/` and exclude `tests/`, `tools/`, `docs/`, and `.github/`.

Before downloading a release, download both archives and `SHA256SUMS.txt` into the same directory and run:

```bash
sha256sum -c SHA256SUMS.txt
```

If only one archive was downloaded, compare its `sha256sum` output with the matching line in `SHA256SUMS.txt`. On Windows PowerShell, use:

```powershell
Get-FileHash .\ImperialAdvent-vX.Y.Z-windows-x86_64.zip -Algorithm SHA256
```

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
| `actions/checkout` | v4.4.0 | `11d5960a326750d5838078e36cf38b85af677262` | https://github.com/actions/checkout/tree/11d5960a326750d5838078e36cf38b85af677262 |
| `actions/upload-artifact` | v4.6.2 | `ea165f8d65b6e75b540449e92b4886f43607fa02` | https://github.com/actions/upload-artifact/tree/ea165f8d65b6e75b540449e92b4886f43607fa02 |

### Other runner software

The workflow runs on GitHub-hosted `ubuntu-24.04`. It uses preinstalled tools: Bash, Git, curl, coreutils, unzip, tar, grep, awk, Python 3 (standard library), and GitHub CLI. Their versions follow the runner image and are not individually pinned. `ubuntu-24.04` is a GitHub runner label, not a digest-pinned container image. The workflow does not run any pipe-to-shell installer.

The workflow installs only the version file and the two release templates needed for these builds into `~/.local/share/godot/export_templates/4.4.1.stable/` on the runner. GitHub discards the hosted runner after the job.
