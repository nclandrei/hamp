# Changelog

## 0.3.0

- Optionally run a pinned workspace Python task once a minute under s6, independent of Amp.

## 0.2.0

- The Amp CLI updates itself on every start and hourly while running; the older CLI bundled
  in the image no longer replaces it.
- The runner is always named `amp-ha`; the `runner_id` option is gone, so only one runner
  shows up.
- Clear log messages for a missing, wrong-kind (`amp_pat_`, `amp login` session) or rejected
  token, without a restart loop. Docs explain which credential to use.

## 0.1.0

- First release: Amp runner with full Home Assistant and Supervisor API access, persistent
  workspace with `AGENTS.md`, `ha` and `ha-ws` helpers.
