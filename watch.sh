#!/bin/bash
# claude-lid-awake v2 (gpt)
# Keeps the Mac awake with the lid closed ONLY while an AI app the user switched on
# (Claude, and/or ChatGPT / Codex) is holding a "working" sleep lock.
# Every other app, and every other moment, sleeps normally.
# Safety: sleep is allowed again on low battery (<20% on battery) or any thermal warning.
PATH=/usr/bin:/bin:/usr/sbin:/sbin
STATE=/var/run/claude-lid-awake.state
FLAGDIR="__FLAGDIR__"   # the widget switches: file "claude" / "gpt" exists = that switch is on
set_sleep_disabled() {   # $1 = 1 keep awake, 0 normal
  [ "$(cat "$STATE" 2>/dev/null)" = "$1" ] && return
  pmset -a disablesleep "$1" && echo "$1" > "$STATE"
  logger -t claude-lid-awake "disablesleep=$1"
}
trap 'pmset -a disablesleep 0; rm -f "$STATE"; exit 0' TERM INT
while true; do
  want=0
  apps=""
  { [ -f "$FLAGDIR/claude" ] || [ -f "$FLAGDIR/enabled" ]; } && apps="Claude"
  [ -f "$FLAGDIR/gpt" ] && apps="${apps:+$apps|}ChatGPT|Codex"
  if [ -n "$apps" ] && pmset -g assertions | grep -Eq "\\(($apps)\\).*(NoIdleSleepAssertion|PreventUserIdleSystemSleep|PreventSystemSleep)"; then
    want=1
    batt=$(pmset -g batt)
    pct=$(echo "$batt" | grep -Eo '[0-9]+%' | head -1 | tr -d '%')
    if echo "$batt" | grep -q "Battery Power" && [ -n "$pct" ] && [ "$pct" -lt 20 ]; then want=0; fi
    if pmset -g therm | grep -Eq 'level set to [1-9]|CPU_Speed_Limit[^0-9]*([0-7]?[0-9])$'; then want=0; fi
  fi
  set_sleep_disabled "$want"
  sleep 10
done
