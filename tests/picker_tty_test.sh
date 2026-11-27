#!/usr/bin/env bash
set -euo pipefail

if ! command -v expect >/dev/null || ! command -v fzf >/dev/null; then
  echo 'picker TTY test skipped (requires expect and fzf)'
  exit 0
fi
repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/bin"
ln -s "$repo_root" "$scratch/plugin root's copy"
export HERDR_PLUGIN_ROOT="$scratch/plugin root's copy" HERDR_BIN_PATH=true
export HERDR_PLUGIN_CONFIG_DIR="$scratch/config" TERM=xterm-256color SHELL=/bin/sh
unset FZF_DEFAULT_OPTS FZF_DEFAULT_OPTS_FILE
export PATH="$scratch/bin:$PATH"
cd "$scratch"
git init -q -b tty-feature
git -c user.name=test -c user.email=t@example.com commit -q --allow-empty -m init

cat > bin/wt <<'WT'
#!/usr/bin/env bash
case "$1" in
  list) echo "$$" > listing.pid; exec sleep 15 ;;
  switch) echo "$2" > switched; printf '{"branch":"tty-feature","action":"existing","path":"."}\n' ;;
esac
WT
chmod +x bin/wt

for key in escape enter; do
  : > listing.pid
  PICK_KEY=$key expect <<'EXPECT'
log_user 0
set timeout 5
set stty_init "rows 36 columns 120"
spawn -noecho bash "$env(HERDR_PLUGIN_ROOT)/picker.sh"
expect {
  -exact "tty-feature" {}
  timeout { puts stderr "fzf did not show the first branch"; exit 1 }
  eof { puts stderr "picker exited before showing a branch"; exit 1 }
}
for {set i 0} {$i < 100 && [file size listing.pid] == 0} {incr i} { after 10 }
if {[file size listing.pid] == 0} { puts stderr "wt list did not start"; exit 1 }
if {$env(PICK_KEY) eq "escape"} { send -- "\033" } else { send -- "\r" }
expect {
  eof {}
  timeout { puts stderr "picker waited for wt list after $env(PICK_KEY)"; exit 1 }
}
exit [lindex [wait] 3]
EXPECT
  # A cancelled producer can briefly be a zombie until its parent reaps it.
  state=$(ps -p "$(<listing.pid)" -o stat= || true)
  [[ -z ${state//[[:space:]]/} || $state == *Z* ]] || { echo 'wt list still running' >&2; exit 1; }
  if [[ $key == escape ]]; then [[ ! -e switched ]]; else [[ $(<switched) == tty-feature ]]; fi
done
echo 'picker TTY tests passed'
