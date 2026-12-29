#!/bin/bash
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
o=$1; mkdir -p "$o"; B=tw.studiox.console
dev=$(xcrun simctl list devices available -j | python3 -c "
import json,re,sys
d=json.load(sys.stdin)['devices']
print(next(x['udid'] for k in sorted([k for k in d if 'iOS' in k],key=lambda k:[int(x) for x in re.findall(r'\d+',k)],reverse=True) for x in d[k] if x['name']=='iPhone 17'))")
xcrun simctl boot "$dev"; limit 400 xcrun simctl bootstatus "$dev" -b | tail -1
xcrun simctl ui "$dev" appearance dark
xcodebuild build -project StudioXConsole.xcodeproj -scheme StudioXConsole -configuration Debug -destination "generic/platform=iOS Simulator" -derivedDataPath build CODE_SIGNING_ALLOWED=NO 2>&1 | grep -E "error:|BUILD"
cp -R build/Build/Products/Debug-iphonesimulator/StudioXConsole.app fix/
limit 60 xcrun simctl status_bar "$dev" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
echo "熱機完 $(date +%T) load $(sysctl -n vm.loadavg)"
one() { # 版本 名稱 秒 參數
  limit 40 xcrun simctl terminate "$dev" $B 2>/dev/null; sleep 1
  limit 90 xcrun simctl launch "$dev" $B $4 >/dev/null || echo "launch 逾時 $1 $2"
  sleep $3; limit 40 xcrun simctl io "$dev" screenshot /tmp/s.png >/dev/null 2>&1 && sips -Z 1100 -s format jpeg -s formatOptions 75 /tmp/s.png --out "$o/$1-$2.jpg" >/dev/null
  echo "$1 $2 $(date +%T)"
}
inst() { limit 180 xcrun simctl install "$dev" "$1/StudioXConsole.app" || echo "install 逾時"; }
for v in old new fix; do
  inst $v; one $v warm 20 "-demo"
  for i in 1 2 3; do one $v "box$i" 10 "-demo -demoRoute mailbox"; done
done
scenes=("home|-demo|14" "inbox|-demo -demoTab inbox|9" "sites|-demo -demoTab sites|9" "orders|-demo -demoTab orders|9" "search|-demo -demoTab search|9" "account|-demo -demoTab account|9" "site|-demo -demoRoute site|10" "order|-demo -demoRoute order|9" "line|-demo -demoRoute line|9" "tools|-demo -demoRoute line -demoTools YES|10" "mail|-demo -demoRoute mail|9" "product|-demo -demoRoute product|10" "xena|-demo -demoRoute xena|9" "sheet|-demo -demoSheet today|10" "voice|-demo -demoVoice YES|12" "welcome||9")
for v in old new fix; do inst $v; for s in "${scenes[@]}"; do IFS='|' read -r n a w <<< "$s"; one $v "$n" "$w" "$a"; done; done
