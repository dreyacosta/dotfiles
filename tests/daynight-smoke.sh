#!/bin/bash

set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
command_path="$repo_dir/bin/omarchy-daynight"
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT
export HOME="$test_dir/home" TZ=Europe/Madrid
export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state"
export TEST_LOG="$test_dir/commands.log" TEST_TEMP="$test_dir/temperature"
export HYPRLAND_INSTANCE_SIGNATURE=session-1
config="$XDG_CONFIG_HOME/omarchy/daynight.conf"
theme_file="$XDG_STATE_HOME/omarchy/current/theme.name"
mkdir -p "$test_dir/bin" "$(dirname "$config")" "$(dirname "$theme_file")"
export PATH="$test_dir/bin:$PATH"

stub() { printf '#!/bin/bash\n%s\n' "$2" >"$test_dir/bin/$1"; }
stub systemctl '[[ "$*" != *is-active* ]] || exit 0; printf "systemctl %s\n" "$*" >>"$TEST_LOG"'
stub systemd-run 'shift 6; exec "$@"'
stub timedatectl 'printf "NTP=yes\nNTPSynchronized=yes\n"'
stub pgrep '[[ "${TEST_HYPRSUNSET_DOWN:-}" != true ]]'
stub omarchy-theme-set 'printf "theme %s\n" "$1" >>"$TEST_LOG"; printf "%s\n" "$1" >"$XDG_STATE_HOME/omarchy/current/theme.name"'
stub hyprctl 'case "$3" in "") cat "$TEST_TEMP" 2>/dev/null ;; *) printf "%s" "$3" >"$TEST_TEMP" ;; esac
[[ -z "$3" ]] || printf "hyprctl %s\n" "$*" >>"$TEST_LOG"; [[ "$2" != identity ]] || printf "hyprctl identity\n" >>"$TEST_LOG"'
stub omarchy-shell 'exit 0'
stub curl '[[ "${TEST_OFFLINE:-}" != true ]] || exit 6; printf "curl %s\n" "$*" >>"$TEST_LOG"
[[ "$*" == *Nowhereville* ]] && echo "{}" || echo "{\"results\":[{\"latitude\":-33.87,\"longitude\":151.21}]}"'
stub omarchy-notification-send 'printf "toast %s\n" "$*" >>"$TEST_LOG"'
chmod +x "$test_dir/bin/"*

fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
log() { cat "$TEST_LOG" 2>/dev/null || true; }
at() { OMARCHY_DAYNIGHT_NOW=$(date -d "$1" +%s) "$command_path" "${@:2}"; }
period() { at "$@" status | sed -n 's/.*(now \(.*\))/\1/p'; }

cat >"$config" <<'EOF'
latitude=40.4168
longitude=-3.7038
day_theme=light
night_theme=dark
night_temperature=2200
EOF

# Solar schedule for Madrid, including both seasons and polar latitudes.
[[ $(period 2026-06-21T14:00) == day ]] || fail "Summer afternoon"
[[ $(period 2026-06-21T21:30) == day ]] || fail "Summer before sunset"
[[ $(period 2026-06-21T22:15) == night ]] || fail "Summer after sunset"
[[ $(period 2026-12-21T08:00) == night ]] || fail "Winter before sunrise"
[[ $(period 2026-12-21T09:00) == day ]] || fail "Winter after sunrise"
for hour in 01 13; do
  [[ $(sed 's/^latitude=.*/latitude=89/' "$config" >"$test_dir/polar.conf" &&
    OMARCHY_DAYNIGHT_CONFIG="$test_dir/polar.conf" period "2026-06-21T$hour:00") == day ]] || fail "Polar day"
  [[ $(OMARCHY_DAYNIGHT_CONFIG="$test_dir/polar.conf" period "2026-12-21T$hour:00") == night ]] || fail "Polar night"
  printf 'sunset_offset=-30\n' >"$test_dir/polar-offset.conf"
  cat "$test_dir/polar.conf" >>"$test_dir/polar-offset.conf"
  [[ $(OMARCHY_DAYNIGHT_CONFIG="$test_dir/polar-offset.conf" period "2026-12-21T$hour:00") == night ]] ||
    fail "Polar night with an offset"
  [[ $(OMARCHY_DAYNIGHT_CONFIG="$test_dir/polar.conf" at "2026-12-21T$hour:00" status) == *"Day from:    none (polar)"* ]] ||
    fail "Status shows a polar switch time"
done
printf 'latitude=64.15\nlongitude=-21.94\n' >"$test_dir/reykjavik.conf"
[[ $(TZ=Atlantic/Reykjavik OMARCHY_DAYNIGHT_CONFIG="$test_dir/reykjavik.conf" at 2026-06-21T12:00 status) != *"polar"* ]] ||
  fail "Status called a sunset after midnight polar"

# Offsets and fixed times are customizable.
printf 'sunset_offset=60\n' >>"$config"
[[ $(period 2026-06-21T22:15) == day ]] || fail "Sunset offset ignored"
printf 'day_start=20:00\nnight_start=08:00\n' >>"$config"
[[ $(period 2026-06-21T21:00) == day ]] || fail "Fixed overnight day"
[[ $(period 2026-06-21T12:00) == night ]] || fail "Fixed overnight night"
sed -i '/sunset_offset\|_start=/d' "$config"

# The timer applies the theme and nightlight once per period.
at 2026-06-21T23:00 check
[[ $(log) == *"theme dark"* && $(log) == *"temperature 2200"* ]] || fail "Night not applied"
: >"$TEST_LOG"
at 2026-06-21T23:01 check
[[ ! -s "$TEST_LOG" ]] || fail "Reapplied an unchanged period"
at 2026-06-22T12:00 check
[[ $(log) == *"theme light"* && $(log) == *"identity"* ]] || fail "Day not applied"

# Settings changes and new sessions apply right away.
: >"$TEST_LOG"
sed -i 's/day_theme=light/day_theme=paper/' "$config"
at 2026-06-22T12:01 check
[[ $(log) == *"theme paper"* ]] || fail "Settings change not applied"
: >"$TEST_LOG"
printf 'dark\n' >"$theme_file"
HYPRLAND_INSTANCE_SIGNATURE=session-2 at 2026-06-22T12:02 check
[[ $(log) == *"theme paper"* ]] || fail "New session not applied"
: >"$TEST_LOG"
sed -i 's/day_theme=paper/day_theme="Paper"/' "$config"
at 2026-06-22T12:02 check
[[ $(log) != *"theme "* ]] || fail "Display name did not match the active theme"

# Manual modes apply immediately and pause the schedule until auto.
: >"$TEST_LOG"
at 2026-06-22T12:03 night --notify
[[ $("$command_path" mode) == night ]] || fail "Night mode not saved"
[[ $(log) == *"theme dark"* && $(log) == *"toast"* ]] || fail "Night mode not applied"
: >"$TEST_LOG"
at 2026-06-22T12:04 check
[[ ! -s "$TEST_LOG" ]] || fail "Paused schedule performed work"
at 2026-06-22T12:05 auto
[[ $("$command_path" mode) == auto && $(log) == *"theme paper"* ]] || fail "Auto did not catch up"

# The nightlight fades from 6500K to night_temperature around the night switch.
cat >"$config" <<'EOF'
day_start=07:00
night_start=20:00
night_temperature=2200
fade_before=30
fade_after=60
EOF
temperature() { cat "$TEST_TEMP"; }
: >"$TEST_LOG"
at 2026-06-23T19:00 check
[[ $(log) == *"identity"* ]] || fail "Day before the fade not neutral"
at 2026-06-23T19:30 check
[[ $(temperature) == 6500 ]] || fail "Fade did not start at 6500K"
at 2026-06-23T20:00 check
[[ $(temperature) == 5067 ]] || fail "Fade at the switch: $(temperature)"
at 2026-06-23T20:59 check
(($(temperature) > 2200 && $(temperature) < 2300)) || fail "Fade near the end: $(temperature)"
at 2026-06-23T21:00 check
[[ $(temperature) == 2200 ]] || fail "Fade did not finish at night_temperature"
: >"$TEST_LOG"
at 2026-06-23T21:01 check
[[ ! -s "$TEST_LOG" ]] || fail "Changed the nightlight after the fade"
at 2026-06-23T20:00 night
[[ $(temperature) == 2200 ]] || fail "Manual night mode faded"
at 2026-06-23T20:00 auto

# identity leaves hyprsunset reporting the old temperature, so day resets it
# and the next night applies again.
at 2026-06-23T20:00 night
at 2026-06-23T20:00 day
[[ $(temperature) == 6500 ]] || fail "Day left a stale temperature"
at 2026-06-23T20:00 night
[[ $(temperature) == 2200 ]] || fail "Night after day not applied"
at 2026-06-23T20:00 auto

# After starting hyprsunset, night keeps resending instead of trusting one readback.
: >"$TEST_LOG"
TEST_HYPRSUNSET_DOWN=true at 2026-06-23T20:00 night
[[ $(log) == *"start hyprsunset.service"* ]] || fail "hyprsunset not started"
(($(grep -c 'temperature 2200' "$TEST_LOG") > 1)) || fail "Did not resend after starting hyprsunset"
at 2026-06-23T20:00 auto

# A new session during the last fade minute still finishes the fade.
at 2026-06-23T20:30 check
HYPRLAND_INSTANCE_SIGNATURE=session-3 at 2026-06-23T20:59 check
HYPRLAND_INSTANCE_SIGNATURE=session-3 at 2026-06-23T21:00 check
[[ $(temperature) == 2200 ]] || fail "Fade not finished after a session change: $(temperature)"

# fade_from sets where the fade starts.
printf 'fade_from=5000\n' >>"$config"
at 2026-06-23T19:30 check
[[ $(temperature) == 5000 ]] || fail "Fade did not start at fade_from"
at 2026-06-23T20:00 check
[[ $(temperature) == 4067 ]] || fail "fade_from at the switch: $(temperature)"

# Empty settings leave that part alone; a missing location is reported.
: >"$TEST_LOG"
printf 'day_start=07:00\nnight_start=19:00\n' >"$config"
at 2026-06-22T20:00 check
[[ ! -s "$TEST_LOG" ]] || fail "Empty themes or nightlight changed something"
[[ $(at 2026-06-22T20:00 status) == *"Nightlight:  not managed"* ]] || fail "Status shows nightlight"
printf '' >"$config"
if at 2026-06-22T20:00 check 2>/dev/null; then fail "Accepted a missing location"; fi

# Without coordinates, Omarchy's weather location is used, and changing it reapplies.
weather="$XDG_STATE_HOME/omarchy/settings/weather.json"
mkdir -p "$(dirname "$weather")"
printf '{"name":"Madrid","latitude":40.4168,"longitude":-3.7038}\n' >"$weather"
printf 'day_theme=light\nnight_theme=dark\n' >"$config"
[[ $(at 2026-06-21T22:15 status) == *"40.4168, -3.7038 (from Omarchy weather: Madrid)"* ]] || fail "Weather location not used"
[[ $(period 2026-06-21T22:15) == night && $(period 2026-06-21T14:00) == day ]] || fail "Weather location schedule"
at 2026-06-21T14:00 check
: >"$TEST_LOG"
printf '{"name":"Sydney","latitude":-33.87,"longitude":151.21}\n' >"$weather"
at 2026-06-21T14:00 check
[[ $(log) == *"theme dark"* ]] || fail "Weather location change not applied"
# A name-only weather location (typed, not picked) is geocoded once and cached.
printf '{"name":"Sydney"}\n' >"$weather"
: >"$TEST_LOG"
[[ $(at 2026-06-21T14:00 status) == *"-33.87, 151.21 (from Omarchy weather: Sydney)"* ]] || fail "Name not geocoded"
at 2026-06-21T14:00 status >/dev/null
(($(grep -c '^curl' "$TEST_LOG") == 1)) || fail "Geocoded the same name twice"
# Offline, a new name keeps the last location found; an unknown name fails.
printf '{"name":"Perth"}\n' >"$weather"
[[ $(TEST_OFFLINE=true at 2026-06-21T14:00 status) == *"-33.87, 151.21"* ]] || fail "Offline lost the last location"
printf '{"name":"Nowhereville"}\n' >"$weather"
if at 2026-06-22T20:00 check 2>/dev/null; then fail "Accepted an unknown weather location"; fi

printf 'Day/night smoke test passed\n'
