#!/bin/bash
# Downloads an adhan (a YouTube link, best from the muezzin's own channel) into the main app, trimmed and at a gentle
# loudness. The name picks which muezzin it is in the settings: umayyad (the default), makkah or madinah. Fetch two or
# three and the family chooses between them in the home screen's settings; with none, the adhan shows silently.
# Usage: tools/fetch-adhan.sh <youtube-url> [umayyad|makkah|madinah]
set -e
[ -n "$1" ] || { echo "usage: $0 <youtube-url> [umayyad|makkah|madinah]"; exit 1; }
NAME="${2:-umayyad}"
case "$NAME" in umayyad|makkah|madinah) ;; *) echo "name must be umayyad, makkah or madinah"; exit 1;; esac
command -v yt-dlp >/dev/null && command -v ffmpeg >/dev/null || { echo "needs yt-dlp and ffmpeg"; exit 1; }
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
yt-dlp -q -x --audio-format mp3 -o "$TMP/a.%(ext)s" "$1"
mkdir -p noor-app/app/src/kahf/res/raw
OUT="noor-app/app/src/kahf/res/raw/adhan_$NAME.mp3"
ffmpeg -v error -y -i "$TMP/a.mp3" -af "silenceremove=start_periods=1:start_threshold=-45dB,loudnorm=I=-18:TP=-2" \
  -ar 44100 -ac 1 -b:a 96k "$OUT"
rm -rf "$TMP"
echo "adhan ($NAME): $(ffprobe -v error -show_entries format=duration -of csv=p=0 "$OUT" | cut -d. -f1) s"
