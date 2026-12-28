# Amp Runner

Runs an [Amp runner](https://ampcode.com/docs/cli/runners) inside Home Assistant. Once it is
running, this machine appears in the runner picker on ampcode.com and in the Amp iOS/macOS
apps, and any thread you start there runs here with full access to Home Assistant.

## Setup

1. Create an access token at <https://ampcode.com/settings/security#access-token>. It starts
   with `sgamp_`.
2. Open the add-on's **Configuration** tab, paste the token into **Amp access token**, save.
3. **Start** the add-on. Turn on **Start on boot** and **Watchdog** if they aren't already on.
4. Open ampcode.com or the Amp app, start a new thread, and pick the runner named `amp-ha`.
   Two directories are offered: the runner's workspace (default, recommended) and
   `/homeassistant` (the Home Assistant config directory).

## Optional periodic task

Leave `task_sha256` unset to run no task. To enable it, review a trusted Python script, save it as
`/data/workspace/.amp/in/task.py`, set the option to its lowercase SHA-256, and restart the add-on.
The script has the add-on's Home Assistant permissions. It runs from `/data/workspace` with Python
isolated mode, without the Amp API key in its environment. This is not a sandbox. Output is discarded.
The task runs at startup and every `task_interval_seconds` (60 to 86400, default 60), skipping missed ticks while busy, with a 25-minute limit.
Changing the script stops execution until you approve its new digest. Clear the option and restart to disable it.

Keep installation-specific scripts and settings in the add-on's persistent `.amp/in/` directory,
outside the image. Use permissions 700 on the directory and 600 on files, and check that Git ignores
them before adding credentials. On upgraded installations with a customized `.gitignore`, add `.amp/in/`
yourself if needed. Never put private values in this repository, the digest field, or command arguments.
Anyone with access to the add-on or its backups may be able to read these files. Keep workspace sharing off.

## Which credential to use

The runner signs in with the token the add-on passes to Amp as `AMP_API_KEY`, the same way
Amp runs in any [non-interactive environment](https://ampcode.com/docs/cli/execute-mode#non-interactive-environments).

| Credential | Works? |
| --- | --- |
| Access token from [Settings → Security](https://ampcode.com/settings/security#access-token), `sgamp_...` | **Yes.** Use this one. |
| Session token stored by `amp login` | No. It expires within an hour and Amp rejects it in `AMP_API_KEY`. |
| Scoped access token, `amp_pat_...` | No. It carries only the scopes picked for the HTTP API and Git, even with every scope selected, not a full CLI sign-in. |
| Service-account API key, `sgamp_sa_...` | Only for workspaces: threads on the runner belong to the workspace's service account, not to you. |

If the token is missing or of the wrong kind, the add-on logs why and stops instead of
restarting over and over. If Amp rejects the token (revoked, deleted, or not allowed by your
workspace's **Allow Personal Access Tokens** policy), the log says so once and the add-on retries
quietly once an hour. Paste a new token and restart the add-on to fix either.

The first start downloads the pre-built image; it does not build on the device.

## What threads can do

Threads run inside the add-on container as the add-on's Supervisor identity. They can:

- read every entity, device, area and service (`http://supervisor/core/api`, WebSocket)
- call any service (lights, media players, climate, covers, locks, ...)
- read history and long-term statistics, including the Energy dashboard's data
- create, edit and delete automations, scripts, scenes and helpers
- read and write the Home Assistant config directory (`/homeassistant`), `/share`, `/backup`
- use the Supervisor API (restart Core, manage add-ons, create backups)

The workspace ships an `AGENTS.md` and two helper commands, `ha` (REST) and `ha-ws`
(WebSocket), so the agent knows how to do all of this without being told. Edit
`AGENTS.md` in the workspace to add house rules or notes about your home; the add-on keeps
your edits (and stops shipping its own updates to that file). `bin/` is restored on every
start.

There are no guardrails. Whoever can start a thread on this runner controls your home. Keep
**Share with workspace** off unless you trust every member of your Amp workspace.

## Options

| Option | Default | Description |
| --- | --- | --- |
| `amp_api_key` | – | Access token from ampcode.com (`sgamp_...`). Required. See above. |
| `remote_terminal` | `true` | Enables the Terminal pane in threads on ampcode.com. |
| `amp_env` | `false` | Inject Secrets & Env Vars configured on ampcode.com into threads. |
| `share_runner` | `false` | Share the runner with your whole Amp workspace. |
| `log_level` | `info` | Add-on log verbosity. |

## Updates

The Amp CLI keeps itself up to date; you never need to update the add-on for a new Amp
release:

- Every time the add-on starts, it runs `amp update` before starting the runner.
- While it runs, the runner [checks hourly](https://ampcode.com/docs/cli/runners#keep-a-runner-updated)
  and restarts into the new version once no thread is running. The add-on keeps
  `amp.updates.mode` at `"auto"` and `amp.runner.autoUpdate.enabled` at `true` so this stays on.
- The updated CLI lives in `/data` and is never replaced by the older copy bundled in the image.

Update the add-on itself only for changes to its own files (`AGENTS.md`, helper scripts,
configuration).

The runner is always named `amp-ha`, so restarts and updates never leave a second runner
behind.

## Where things are stored

Everything persists in the add-on's `/data` volume, which is included in Home Assistant
backups:

- `/data/home` – Amp's home (`~/.config/amp`, `~/.amp`, logs)
- `/data/workspace` – the runner's workspace, a Git repository
