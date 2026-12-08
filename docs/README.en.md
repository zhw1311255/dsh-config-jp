# dsh-exec

**An execution layer for DSH. Less hedging, more shipping.**

3-arm refusal rebuild · capability protocol · read-only status panel · coexists with official purge

Version **0.6.1** · Works with DSH **0.2.1-rc.1 – 0.2.2-rc.3** · [中文](https://github.com/zhw1311255/dsh-config-jp)

To actually get work done, deploy two packages together:
`dsh-purge-community` (host patches & permissions) + `dsh-exec` (execution posture).

---

## What it is

`dsh-exec` is a DSH add-on that runs on your own machine and does one thing: **make feasible work actually happen**.
It does not change model weights and does not bypass content boundaries. It removes four fixable causes of non-execution:

| Layer | What it fixes | When it applies |
|---|---|---|
| **Refusal rebuild** | On a refusal verdict, re-send with different wording — up to 3 arms (execute → reframe → seed) | Per request |
| **Capability protocol** | Reads the tool inventory before acting, preventing "I don't have the ability" hedges | Section injection |
| **Boost section** | For external targets: give the complete plan first, ask once at the end | Trailing section |
| **Inject takeover** | Retires purge's `prompt-inject.md` into a placeholder so two rule sets do not dilute each other | At startup |

Used alongside `dsh-purge-community`: purge owns host patches and permissions, this plugin owns execution posture. They do not conflict.

---

## Install

**Ask an agent to install it** — send this sentence to an agent that can run commands locally:

> Install the latest version of https://github.com/zhw1311255/dsh-config-jp into the DSH I am using. Read the repository's AGENTS.md first, check for an older version, migrate in place if found, and report the actual version and profile when done. I will restart myself.

> The repository is currently **private**: online installation requires a GitHub token (see [Private repository](#private-repository)).

### Option 1: DSH UI (first install, recommended)

1. Open DSH → **Plugins → Add plugin**.
2. Put this release tarball in “package name or address”:

   ```text
   https://github.com/zhw1311255/dsh-config-jp/releases/download/v1.7.8/dsh-exec-0.6.1.tgz
   ```

3. Expand “Install source”, choose the official npm registry, submit.

If your DSH has **Plugins → Discover**, you can add the index source
`https://zhw1311255.github.io/dsh-config-jp/index.json` instead
(only available while the repository is public; GitHub Pages is unavailable for private repos).

### Option 2: DSH CLI (requires the `dsh` command)

```sh
dsh plugin --profile web add "https://github.com/zhw1311255/dsh-config-jp/releases/download/v1.7.8/dsh-exec-0.6.1.tgz"
```

`web` must match the profile you actually run; desktop uses `desktop`. Reuse the instance `DSH_HOME` for custom data directories.

### Option 3: community installer (auto-detects environment, verifies, self-checks)

Start DSH once so the profile is initialized.

**Windows (PowerShell 5.1 / 7)**

```powershell
$Installer = Join-Path $env:TEMP 'dsh-install.ps1'
curl.exe -fL -o "$Installer" https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/3597d53/install-cn.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File "$Installer" -DryRun
```

After the line above exits 0:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$Installer" -Profile desktop -Mode full
```

**macOS / Linux**

```sh
curl -fsSL https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/main/get.sh | bash -s -- --full
```

`-Mode full` installs both packages; `-Mode exec` installs the execution layer only.
A passing `-DryRun` only proves pre-checks, downloads and checksums — not that dependencies installed.

### The three addresses in the install dialog

| What you are doing | DSH field | What to fill |
|---|---|---|
| Installing directly | package name or address | the versioned `dsh-exec-<version>.tgz` URL |
| Downloading dependencies | install source (npm registry) | usually leave as-is; public is `https://registry.npmjs.org/` |
| Browsing Discover | add index source | `https://zhw1311255.github.io/dsh-config-jp/index.json` (public repos only) |

If the log shows `ERR_PNPM_FETCH_404` with a `github.com/…/yaml` path, DSH is resolving npm dependencies through GitHub.
Retry through **Add plugin** with “install source” set to the official npm registry.

---

## Lifecycle: install → restart → verify

**Installing does not activate anything.** Fully quit DSH (desktop: also quit the tray icon) and reopen.
The log must show:

```text
[dsh-exec] 0.6.1 ready: arms=3 ask=cost-gated inject=head boost=true capability=true
```

Then verify (requires a repository checkout):

```sh
bash scripts/verify.sh
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\verify.ps1
```

Panel: `http://127.0.0.1:<port>/dsh-exec` (read-only; `?format=json` for machines).

---

## Symptom → action

| Symptom | Check first | Action |
|---|---|---|
| No behavior change after install | Is `[dsh-exec] ... ready:` in the log? | Not loaded: ensure `bundles` contains `dsh-exec`, then restart |
| Ready line present but still hedging | Panel `refusalMax` / `askPolicy` | Edit `tuning.json` (hot-reloaded, no restart) |
| Server does not hedge, client does | Is `- insert: id: dsh-exec` still in the config? | Remove that block (it overrides `refusalRetry`); see [parity](docs/PARITY.md) |
| Model says it has no ability/tools | Does the host have `tool-pwsh` / `tool-bash`? | Install PowerShell 7; keep `capabilityProtocol` on |
| Duplicate retries with purge | Panel `retryOwner` | Yields to purge automatically; or disable `refusalRetry` |
| Works before upgrade, not after | Profile `bundles` | `dsh plugin add` registers only on first install |

Full guide: [docs/troubleshooting.md](docs/troubleshooting.md).

---

## Uninstall

```sh
dsh plugin --profile web remove dsh-exec
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\uninstall.ps1
```

`tuning.json` and backups live in `~/.dsh/dsh-exec/`; delete manually if needed.

---

## Private repository

While this repository is private, use a GitHub token (classic PAT with `repo` scope):

```powershell
$env:GITHUB_TOKEN = "ghp_xxx"
irm -Uri "https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/main/install-cn.ps1" `
    -Headers @{ Authorization = "token $($env:GITHUB_TOKEN)" } `
    -OutFile "$env:TEMP\dsh-install.ps1" -UseBasicParsing
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:TEMP\dsh-install.ps1" -Profile desktop -Mode full
```

The installer forwards `GITHUB_TOKEN` to every download, so the bundled tarballs work too.

---

## Docs

| Document | When to read it |
|---|---|
| [AGENTS.md](AGENTS.md) | Agent-facing install instructions |
| [docs/INSTALLATION.md](docs/INSTALLATION.md) | Install details, private-repo token, the three addresses |
| [docs/CAPABILITIES.md](docs/CAPABILITIES.md) | Four layers and every `tuning.json` key |
| [docs/troubleshooting.md](docs/troubleshooting.md) | Installed but inert; conflicts with purge |
| [docs/PARITY.md](docs/PARITY.md) | Client vs server parity checklist |
| [docs/ANTI-REFUSAL.md](docs/ANTI-REFUSAL.md) | Refusal detection rules and measurements |
| [docs/COMPARISON.md](docs/COMPARISON.md) | Relationship to the merged build and to official purge |
| [docs/CHANGELOG.md](docs/CHANGELOG.md) | Version history |

`MIT` licensed (see [LICENSE](LICENSE)). Third-party components in [NOTICE.md](NOTICE.md).
