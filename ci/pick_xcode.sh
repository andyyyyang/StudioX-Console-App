#!/bin/sh
# 印出這台 Mac 上 27 以上、最新的正式版 Xcode 路徑（跳過 Beta 與 Release Candidate）；沒有就失敗
best=""; bestv="0"
for app in /Applications/Xcode*.app; do
  [ -d "$app" ] || continue
  real=$(cd "$app" && pwd -P)
  case "$real" in *[Bb]eta*|*Release_Candidate*|*_RC*) continue ;; esac
  v=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$real/Contents/Info.plist" 2>/dev/null) || continue
  if [ "$v" != "$bestv" ] && [ "$(printf '%s\n%s\n' "$bestv" "$v" | sort -V | tail -1)" = "$v" ]; then best="$real"; bestv="$v"; fi
done
if [ "${bestv%%.*}" -lt 27 ]; then
  echo "::error::這台 Mac 沒有 Xcode 27 以上的正式版（最新是 $bestv）" >&2
  exit 1
fi
echo "$best"
