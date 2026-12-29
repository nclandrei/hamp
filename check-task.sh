#!/usr/bin/env bash
# Run one iteration of the shipped service, never the installed workspace.
set -euo pipefail
service=amp_runner/rootfs/etc/services.d/workspace-task/run
work=$(realpath "$(mktemp -d)")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/workspace/.amp/in" "$work/bin"
printf '#!/bin/sh\nexit 0\n' > "$work/bin/sleep"
chmod +x "$work/bin/sleep"
sed 's|/data/|./|g; s/^    sleep /    exec sleep /' "$service" > "$work/run"
if grep -q '/data' "$work/run"; then exit 1; fi
cd "$work"
task=workspace/.amp/in/task.py
cat > "$task" <<'PY'
import os, pathlib
assert os.environ['SUPERVISOR_TOKEN'] == 'fixture' and 'AMP_API_KEY' not in os.environ
with pathlib.Path('runs').open('a') as f:
    f.write('ran\n')
PY
pin=$(sha256sum "$task" | cut -d' ' -f1)
check() {
    printf '{"task_sha256":"%s","task_interval_seconds":%s}\n' "$1" "$2" > options.json
    timeout 5 env -i PATH="$PWD/bin:/usr/bin:/bin" SUPERVISOR_TOKEN=fixture AMP_API_KEY=fixture bash run 2>log
    [[ $(cat log) == "$3" ]]
}
check '' 60 ''
check "$pin" 59 'Check periodic task digest and interval.'
[[ ! -e workspace/runs ]]
check "$pin" 60 ''
[[ $(wc -l < workspace/runs) == 1 ]]
echo '# changed' >> "$task"
check "$pin" 60 'Periodic task failed or did not match its approved digest.'
[[ $(wc -l < workspace/runs) == 1 ]]
echo 'PASS disabled, interval, pinned execution, environment, changed bytes'
