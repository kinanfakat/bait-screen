#!/bin/bash
# A check-up of شاشة البيت on the TV, read from the laptop, changing nothing: are the apps there and alive, is the next
# adhan set, did any adhan come late or get missed, can the app reach the TV from inside, did anything crash.
# Usage: tools/doctor.sh <tv-ip>[:port]
. "$(dirname "$0")/env.sh"; tv_addr "$1"
ok()   { echo "✅ $*"; }
warn() { echo "⚠️  $*"; }
bad()  { echo "⛔ $*"; }
sh()   { adb -s "$D" shell "$@" 2>/dev/null | tr -d '\r'; }

echo "شاشة البيت · فحص التلفزيون $D"
echo "Android $(sh getprop ro.build.version.release) · $(sh getprop ro.product.manufacturer) $(sh getprop ro.product.model)"

# the apps
if sh pm list packages app.noortv.kahf | grep -q kahf; then ok "the main app is installed ($(sh dumpsys package app.noortv.kahf | grep -m1 versionName | sed 's/ *versionName=//'))"
else bad "the main app (app.noortv.kahf) is not installed: run tools/install-noor.sh"; fi
if [ -n "$(sh pidof app.noortv.kahf)" ]; then ok "the main app is running"
else warn "the main app is not running: adb shell am broadcast -n app.noortv.kahf/app.noortv.Reminder"; fi
home=$(sh cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME | tail -1)
case "$home" in com.gathin.tvhome/*) ok "the home screen is شاشة البيت's";; *) warn "the home screen is $home";; esac

# the diary
LOG=$(sh cat /sdcard/Android/data/app.noortv.kahf/files/adhan.log)
if [ -z "$LOG" ]; then
  warn "no adhan diary yet (it is written from the next adhan event on)"
else
  next=$(echo "$LOG" | grep -E "set: p=" | tail -1 | sed 's/.*set: //')
  [ -n "$next" ] && ok "next adhan: $next"
  fires=$(echo "$LOG" | grep -c "adhan starts")
  ok "adhans played in the diary: $fires"
  late=$(echo "$LOG" | grep -E "LATE|missed:" | tail -3)
  [ -n "$late" ] && { warn "late or missed:"; echo "$late" | sed 's/^/     /'; } || ok "none late, none missed"
  noadb=$(echo "$LOG" | grep -E "memguard|local adb: asking" | tail -1 | grep -c "no adb")
  asked=$(echo "$LOG" | grep -E "memguard|local adb: asking" | tail -1 | grep -c "asking")
  if [ "$asked" = "1" ]; then
    ok "the app asked the TV for its own connection ($(echo "$LOG" | grep "local adb: asking" | tail -1 | cut -c1-11)); the next cleaning confirms it"
  else
  [ "$noadb" = "1" ] && warn "the app cannot reach the TV from inside (the TV forgot it): adb -s $D shell am broadcast -a app.noortv.LOCAL_ADB -n app.noortv.kahf/app.noortv.Reminder, then «Always allow» on the TV" \
    || ok "the app reaches the TV from inside"
  fi
  closed=$(echo "$LOG" | grep -E "adhan screen (covered|closed while)" | tail -3)
  [ -n "$closed" ] && { warn "the adhan screen was covered or closed early (the sound may have gone on):"; echo "$closed" | sed 's/^/     /'; }
fi

# permissions the adhan needs
for op in SYSTEM_ALERT_WINDOW GET_USAGE_STATS; do
  sh appops get app.noortv.kahf $op | grep -q allow && ok "$op allowed" || bad "$op not allowed: adb shell appops set app.noortv.kahf $op allow"
done

# crashes
crash=$(sh logcat -d -b crash | grep -E "Process: (app.noortv|com.gathin)" | sort | uniq -c)
[ -n "$crash" ] && { bad "crashes since the TV started:"; echo "$crash" | sed 's/^/     /'; } || ok "no crashes since the TV started"

echo "memory free: $(sh grep MemAvailable /proc/meminfo | awk '{print int($2/1024)}') MB"
