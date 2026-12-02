#!/bin/bash
# A check-up of شاشة البيت on the TV, read from the laptop, changing nothing: are the apps there and alive, is the next
# adhan set, did any adhan come late or get missed, can the app reach the TV from inside, did anything crash.
# The messages are in Arabic, for the family; the fixes it suggests are commands for Claude to run.
# Usage: tools/doctor.sh <tv-ip>[:port]
. "$(dirname "$0")/env.sh"; tv_addr "$1"
ok()   { echo "✅ $*"; }
warn() { echo "⚠️  $*"; }
bad()  { echo "⛔ $*"; }
sh()   { adb -s "$D" shell "$@" 2>/dev/null | tr -d '\r'; }
PRAYERS=(الفجر الظهر العصر المغرب العشاء)
prayer() { local i="$1"; [ "$i" -ge 0 ] 2>/dev/null && [ "$i" -le 4 ] && echo "${PRAYERS[$i]}" || echo "أذان"; }

echo "شاشة البيت · فحص التلفزيون $D"
echo "أندرويد $(sh getprop ro.build.version.release) · $(sh getprop ro.product.manufacturer) $(sh getprop ro.product.model)"

# the apps
if sh pm list packages app.noortv.kahf | grep -q kahf; then ok "التطبيق الأساسي مركّب"
else bad "التطبيق الأساسي مو مركّب. الحل: tools/install-noor.sh"; fi
if [ -n "$(sh pidof app.noortv.kahf)" ]; then ok "التطبيق الأساسي شغّال"
else warn "التطبيق الأساسي مو شغّال. الحل: adb shell am broadcast -n app.noortv.kahf/app.noortv.Reminder"; fi
home=$(sh cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME | tail -1)
case "$home" in com.gathin.tvhome/*) ok "الشاشة الرئيسية هي شاشة البيت";; *) warn "الشاشة الرئيسية هي $home، مو شاشة البيت";; esac

# the diary
LOG=$(sh cat /sdcard/Android/data/app.noortv.kahf/files/adhan.log)
if [ -z "$LOG" ]; then
  warn "لسا ما في دفتر أذان (بينكتب من أول أذان أو تنبيه جاي)"
else
  next=$(echo "$LOG" | grep -E "set: p=" | tail -1)
  if [ -n "$next" ]; then
    p=$(echo "$next" | sed -E 's/.*set: p=([0-9-]+).*/\1/'); at=$(echo "$next" | sed -E 's/.* at ([0-9-]+ [0-9:]{5}).*/\1/')
    ok "الأذان الجاي: $(prayer "$p") · $at"
  fi
  fires=$(echo "$LOG" | grep -c "adhan starts")
  ok "عدد الأذانات بالدفتر: $fires (من $(echo "$LOG" | grep -m1 -E "^[0-9]{2}-[0-9]{2} " | cut -c1-5))"
  late=$(echo "$LOG" | grep -E "LATE|missed:" | tail -3)
  if [ -n "$late" ]; then warn "في أذان تأخّر أو فات:"; echo "$late" | sed 's/^/     /'
  else ok "ولا أذان تأخّر ولا فات"; fi
  lastadb=$(echo "$LOG" | grep -E "memguard|local adb: asking" | tail -1)
  case "$lastadb" in
    *"local adb: asking"*) ok "التطبيق طلب إذن الاتصال الداخلي ($(echo "$lastadb" | cut -c1-11))، والتأكيد مع أول تنظيف ذاكرة" ;;
    *"no adb"*) warn "التطبيق مو قادر يتصل بالتلفزيون من جوّا (التلفزيون نسي الإذن). الحل: adb -s $D shell am broadcast -a app.noortv.LOCAL_ADB -n app.noortv.kahf/app.noortv.Reminder، وبعدها «السماح دائماً» على التلفزيون" ;;
    "") ;;
    *) ok "التطبيق متصل بالتلفزيون من جوّا" ;;
  esac
  closed=$(echo "$LOG" | grep -E "adhan screen (covered|closed while)" | tail -3)
  if [ -n "$closed" ]; then warn "شاشة الأذان انغطّت أو سكّرت بكير (الصوت ممكن يكون كمّل):"; echo "$closed" | sed 's/^/     /'; fi
  # how each of the last five adhans ended
  echo "آخر الأذانات:"
  echo "$LOG" | awk '
    function out() { if (s != "") print "     " s " · " (e == "" ? "ما انوقف بزر" : e) }
    / adhan starts: p=/ { out(); match($0, /p=-?[0-9]+/); p = substr($0, RSTART+2, RLENGTH-2)
      n = split("الفجر الظهر العصر المغرب العشاء", P, " "); name = (p >= 0 && p <= 4) ? P[p+1] : "تجربة"
      s = name " " substr($0, 1, 11); e = ""; t0 = $2; next }
    s != "" && /adhan finished/ { e = "✅ كمل للآخر" }
    s != "" && /adhan sound failed/ { e = "⛔ الصوت ما اشتغل" }
    s != "" && /adhan screen: key/ { split(t0, a, ":"); split($2, b, ":")
      d = (b[1]*3600 + b[2]*60 + b[3]) - (a[1]*3600 + a[2]*60 + a[3]); if (d < 0) d += 86400
      e = "انوقف بزر بعد " d " ثانية" }
    END { out() }' | tail -5
  philips=$(echo "$LOG" | grep -c "Philips switch-off countdown")
  [ "$philips" -gt 0 ] && ok "عدّاد إطفاء فيليبس انجاوب $philips مرة"
fi

# permissions the adhan needs
for op in SYSTEM_ALERT_WINDOW GET_USAGE_STATS; do
  name=$([ "$op" = SYSTEM_ALERT_WINDOW ] && echo "الظهور فوق التطبيقات" || echo "معرفة التطبيق المفتوح")
  if sh appops get app.noortv.kahf $op | grep -q allow; then ok "إذن $name موجود"
  else bad "إذن $name ناقص. الحل: adb shell appops set app.noortv.kahf $op allow"; fi
done

# crashes
crash=$(sh logcat -d -b crash | grep -E "Process: (app.noortv|com.gathin)" | sort | uniq -c)
if [ -n "$crash" ]; then bad "في انهيارات من آخر تشغيل للتلفزيون:"; echo "$crash" | sed 's/^/     /'
else ok "ما في ولا انهيار من آخر تشغيل للتلفزيون"; fi

echo "الذاكرة الفاضية: $(sh grep MemAvailable /proc/meminfo | awk '{print int($2/1024)}') ميغا"
