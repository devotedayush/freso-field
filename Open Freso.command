#!/bin/zsh
set -eu

project_dir=${0:A:h}
support_dir="$HOME/Library/Application Support/Freso Field"
profile_dir="$support_dir/Nano Chrome"
chrome_bin="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
origin="http://127.0.0.1:4179"

is_freso() {
  /usr/bin/curl -fsS --max-time 2 "$origin/package.json" 2>/dev/null | /usr/bin/cmp -s - "$project_dir/package.json"
}

if [[ ! -x "$chrome_bin" ]]; then
  print -u2 "Install Google Chrome in Applications to run Freso Field."
  exit 1
fi
mkdir -p "$support_dir"
if ! is_freso; then
  if /usr/bin/nc -z -w 1 127.0.0.1 4179; then
    print -u2 "Port 4179 is in use by a different service. Close that service and reopen Freso."
    exit 1
  fi
  nohup python3 -B "$project_dir/scripts/serve_local.py" --port 4179 </dev/null >"$support_dir/server.log" 2>&1 &!
  for attempt in {1..30}; do
    is_freso && break
    sleep 0.2
  done
  if ! is_freso; then
    print -u2 "Freso could not start. Check $support_dir/server.log."
    exit 1
  fi
fi
/usr/bin/open -na "/Applications/Google Chrome.app" --args --user-data-dir="$profile_dir" --no-first-run --no-default-browser-check "$origin/#plan"
