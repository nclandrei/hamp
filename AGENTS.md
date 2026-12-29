# Agent guidance

## Workflow

- Work directly on `main` only; no branches or PRs. Ask before push, deploy or any live access. Changes under `amp_runner/` pushed to main can publish GHCR images via `.github/workflows/build.yaml`. Production proof is approved read-only, redacted logs only; no registering a runner, changing options, triggering tasks, restarting HA or controlling devices.
- Mac work only on `personal`; stop if offline, never use `bridgit` or `satellite`.

## HAOS Amp Runner

- `amp_runner/config.yaml` and `Dockerfile` target aarch64 and amd64. Keep slug `amp_runner`, image tags aligned with manifest version and fixed runner ID `amp-ha`. `rootfs/run.sh` bootstraps a self-updating CLI under `/data/home`, preserves `/data/workspace` and waits for an existing runner after updates. Missing/scoped tokens stop cleanly; rejected tokens back off hourly. Never log options or tokens.
- `amp_runner/rootfs/opt/workspace/` is the installed template, not development instructions. Its HA helpers have administrative reach. Don't launch `run.sh` locally. The independent s6 `etc/services.d/workspace-task/run` must stay opt-in, validate 60–86400 seconds, hash and execute the same bytes, and keep Amp credentials out of Python.

## Verify offline

- From root on Linux with Bash, jq, coreutils and Python 3, run `bash -n amp_runner/rootfs/run.sh`, `bash -n amp_runner/rootfs/etc/services.d/workspace-task/run` and `time bash check-task.sh`. The check redirects `/data` into a temporary tree, substitutes sleep and runs one cycle per case. Set `TMPDIR` to an absolute scratch directory in an orb. Debug with `bash -x check-task.sh` only on these synthetic inputs.
- Use `proving-changes` before and after: capture terminal video plus trace, exit status and marker counts. Disabled and 59 seconds produce zero runs, a matching pin at 60 produces one, changed bytes leave one and emit the digest failure. Compare median elapsed time over five runs, not as a measure of HA startup. Confirm scratch cleanup. For runner lifecycle changes, separately request an isolated HAOS test: record restart/update and compare PID counts, runner identity and persisted workspace before/after; stop and discard the test instance. Fixture success doesn't prove s6 or registration.
