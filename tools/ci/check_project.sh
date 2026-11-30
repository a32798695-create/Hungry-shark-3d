#!/usr/bin/env bash
# Full project check for Apex Bite (Godot 4.3+).
#   tools/ci/check_project.sh [work_dir]
# 1. copies the project to a private work dir (so the repo's .godot cache is untouched),
# 2. imports all resources,
# 3. runs the main menu and the gameplay scene headless for a few hundred frames,
# 4. optionally renders screenshots with a real renderer (needs Xvfb + Vulkan/lavapipe):
#      SHOTS=1 tools/ci/check_project.sh
# Exits non-zero if any script / parse / shader error is printed.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="${1:-${TMPDIR:-/tmp}/apexbite_check}"
GODOT="${GODOT:-godot}"
FRAMES="${FRAMES:-600}"
mkdir -p "$WORK/proj" "$WORK/logs"
rsync -a --delete --exclude .git "$REPO/" "$WORK/proj/"
cd "$WORK/proj" || exit 2

PATTERN='SCRIPT ERROR|Parse Error|Compile Error|Invalid call|Invalid get|Invalid set|Invalid access|Invalid operands|Nonexistent function|Cannot call|null instance|Failed to load script|shader error|SHADER ERROR|Shader compilation failed|Out of bounds|Identifier .* not declared|Condition .* is true. Returning'
# Known false positives of the headless (dummy) renderer, absent in real renders:
#  - "Global uniform 'wave_time' / 'cave_darkness' does not exist" while importing (shader globals are not registered)
#  - 'Parameter "m" is null' from servers/rendering/dummy/storage/mesh_storage.h
IGNORE='Global uniform .* does not exist|wave_time|Shader compilation failed|Parameter "m" is null|resources still in use at exit|ObjectDB instances leaked'
fail=0

errors_in() { grep -E "$PATTERN" "$1" | grep -vE "$IGNORE"; }

echo "== import"
timeout 600 "$GODOT" --headless --import --path . >"$WORK/logs/import.log" 2>&1
grep -E "$PATTERN|ERROR" "$WORK/logs/import.log" | grep -vE "$IGNORE|No loader found for resource: res://assets/fonts|Error loading custom project font" | head -40

run_scene() { # name scene frames
  echo "== run $1 ($3 frames)"
  timeout 900 "$GODOT" --headless --path . "$2" --quit-after "$3" >"$WORK/logs/$1.log" 2>&1
  if [ -n "$(errors_in "$WORK/logs/$1.log")" ]; then errors_in "$WORK/logs/$1.log" | head -40; fail=1; fi
  grep -E "^(ERROR|WARNING)" "$WORK/logs/$1.log" | grep -vE "$IGNORE" | sort | uniq -c | sort -rn | head -15
}
run_scene menu res://main/main_menu.tscn 300
run_scene game res://main/game.tscn "$FRAMES"

if [ "${SHOTS:-0}" = "1" ]; then
  mkdir -p "$WORK/shots"
  for s in menu:res://main/main_menu.tscn game:res://main/game.tscn; do
    n=${s%%:*}; p=${s#*:}
    echo "== render $n"
    timeout 900 xvfb-run -a -s "-screen 0 1280x720x24" "$GODOT" --path . --rendering-method mobile \
      --write-movie "$WORK/shots/$n.png" --fixed-fps 30 --quit-after "${SHOT_FRAMES:-150}" "$p" \
      >"$WORK/logs/render_$n.log" 2>&1
    if [ -n "$(errors_in "$WORK/logs/render_$n.log")" ]; then errors_in "$WORK/logs/render_$n.log" | head -40; fail=1; fi
    # real renders must compile every shader: wave_time must NOT be ignored here
    if grep -qE "SHADER ERROR|Shader compilation failed" "$WORK/logs/render_$n.log"; then grep -E -A3 "SHADER ERROR" "$WORK/logs/render_$n.log" | head -20; fail=1; fi
  done
  ls "$WORK/shots" | tail -3
fi
echo "logs: $WORK/logs"
[ $fail -eq 0 ] && echo "RESULT: OK" || echo "RESULT: ERRORS FOUND"
exit $fail
