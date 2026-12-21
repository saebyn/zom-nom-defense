#!/usr/bin/env bash
# Stand in for Godot so a broken runner can't touch local Save Slots.
set -eu
cd "$(dirname "$0")/.."
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export XDG_DATA_HOME="$root/player"
mkdir "$XDG_DATA_HOME"
export PATH="$root:$PATH"
cat > "$root/godot" <<'EOF'
#!/usr/bin/env bash
set -eu
test -d "$XDG_DATA_HOME"
echo "$XDG_DATA_HOME"
exit 23
EOF
chmod +x "$root/godot"

for run in 1 2; do
  status=0
  data=$(./run_tests.sh) || status=$?
  test "$status" = 23
  test "$data" != "$XDG_DATA_HOME"
  test ! -e "$data"
  test "$data" != "${previous:-}"
  previous=$data
done
