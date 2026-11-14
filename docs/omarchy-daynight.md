# Day/night on Omarchy

`omarchy-daynight` switches the Omarchy theme and the hyprsunset nightlight
between day and night, either at sunrise/sunset or at fixed times. The Omarchy
installer links the command, its settings, a menu entry under
**Appearance > Day/night**, and a user timer that checks once a minute.

## Settings

Everything is in `config/omarchy/daynight.conf` (linked to
`~/.config/omarchy/daynight.conf`). Open it from the menu with **Edit settings**,
or with `omarchy-daynight edit`. Changes apply within a minute.

| Setting | Meaning |
| --- | --- |
| `latitude`, `longitude` | Location for sunrise and sunset, in decimal degrees; empty uses Omarchy's weather location |
| `sunrise_offset`, `sunset_offset` | Minutes to shift the solar times; negative is earlier |
| `day_start`, `night_start` | Fixed `HH:MM` times; when set, they replace the sun |
| `day_theme`, `night_theme` | Names from `omarchy theme list`; empty keeps the current theme |
| `night_temperature` | Nightlight temperature in Kelvin; empty leaves the nightlight alone |
| `fade_before`, `fade_after` | Minutes before and after the night switch over which the nightlight fades in |
| `fade_from` | Temperature the fade starts at, in Kelvin; default 6500 (neutral) |

With `latitude` and `longitude` empty, the location comes from Omarchy's weather
panel (`~/.local/state/omarchy/settings/weather.json`, set with the panel or
`omarchy-weather-location --set <name> <lat>,<lon>`). Changing it there applies
within a minute. The panel saves only a name when one is typed and confirmed
before its suggestions load; that name is looked up once with Open-Meteo's
geocoder (as the panel does) and cached in `~/.local/state/omarchy/daynight/geocode`.
Offline, the last location found is kept and the lookup retries each minute.
The panel's IP auto-detection is not used, so a location must be set;
`omarchy-daynight status` shows which location is in use.

## Sunset fade

With `fade_before=30` and `fade_after=60`, the nightlight starts at `fade_from`
(default 6500K, neutral) 30 minutes before the night switch and warms in a straight line until it
reaches `night_temperature` 60 minutes after. The timer steps it once a minute,
about 50K per step, and computes each step from the clock, so a missed minute
or a resume from suspend lands on the right value. Outside the fade the screen
has no tint during the day (hyprsunset identity) and `night_temperature` at
night. Set both to `0` to switch at once. Manual `day` and `night` modes skip the
fade, and during the fade the schedule overrides manual nightlight changes.

## Fixed times

Both fixed times can be set, or just one to combine a fixed time with the sun.
Overnight schedules such as `day_start=20:00` and `night_start=08:00` work too.
Limits: a fade that crosses local midnight is cut off at midnight, and fixed
times inside the hour skipped by the spring DST change are invalid that day.

## Modes

```bash
omarchy-daynight auto    # follow the schedule (default)
omarchy-daynight day     # stay in day mode until auto
omarchy-daynight night   # stay in night mode until auto
omarchy-daynight status  # mode, today's switch times, and settings
```

Add `--notify` to show a toast, for example from a key binding. The mode is
stored in `~/.local/state/omarchy/daynight/mode` and survives reboots.

The schedule applies once per switch, login session, and settings change. A
theme or nightlight change made with Omarchy's own tools stays until the next
switch, except that hyprsunset's noon profile clears a manual nightlight. Checks wait for the graphical session and for NTP to synchronize the
clock, which matters on machines that boot with a stale clock.

Solar times use the NOAA approximation and are accurate to a few minutes. At
polar latitudes the whole day counts as day or as night.

## hyprsunset

The repository owns `~/.config/hypr/hyprsunset.conf`. Its only profile is an
identity (no tint) profile at 12:00. hyprsunset applies it when it starts, so it
starts untinted, and again every day at noon. Omarchy's default puts it at
07:00, which would clear the nightlight before a late winter sunrise. A night
period that contains noon (an overnight fixed schedule or polar night) loses
the nightlight at 12:00. If that happens, or hyprsunset restarts at night, run
`omarchy-daynight auto` to restore it.

## Troubleshooting

```bash
systemctl --user status omarchy-daynight.timer
journalctl --user -u omarchy-daynight.service
```
