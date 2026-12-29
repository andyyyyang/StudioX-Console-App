#!/bin/bash
# 用法：compare_shots.sh <app> <out>
app=$1; out=$2; mkdir -p "$out"
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
sim() { xcrun simctl list devices available -j | python3 -c "
import json,re,sys
d=json.load(sys.stdin)['devices']
for k in sorted([k for k in d if 'iOS' in k],key=lambda k:[int(x) for x in re.findall(r'\d+',k)],reverse=True):
  for x in d[k]:
    if x['name']==sys.argv[1]: print(x['udid']); print(k,x['name'],file=sys.stderr); sys.exit()
" "$1"; }
scenes=("welcome|" "home|-demo|13" "sheet|-demo -demoSheet today|9" "decisions|-demo -demoSheet today -demoScroll decisions|11"
 "sites|-demo -demoTab sites" "orders|-demo -demoTab orders" "inbox|-demo -demoTab inbox" "account|-demo -demoTab account" "search|-demo -demoTab search"
 "site|-demo -demoRoute site|10" "xena|-demo -demoRoute xena" "line|-demo -demoRoute line" "tools|-demo -demoRoute line -demoTools YES|10" "thread|-demo -demoRoute thread"
 "order|-demo -demoRoute order" "order-amounts|-demo -demoRoute order -demoScroll amounts" "shipped|-demo -demoRoute shipped" "member|-demo -demoRoute member"
 "mailbox|-demo -demoRoute mailbox" "mailthread|-demo -demoRoute mailthread" "mailattach|-demo -demoRoute mailthread -demoAttach YES|9" "attachment|-demo -demoRoute mailthread -demoOpenAttachment YES|10"
 "mail|-demo -demoRoute mail" "linepush|-demo -demoRoute linepush" "promotion|-demo -demoRoute linepush -demoScroll compose|10" "campaign|-demo -demoRoute campaign" "pending|-demo -demoRoute pending"
 "report|-demo -demoRoute report|10" "report-regions|-demo -demoRoute report -demoScroll regions|12" "traffic|-demo -demoRoute traffic|10" "products|-demo -demoRoute products" "product|-demo -demoRoute product|10"
 "console|-demo -demoRoute console" "console-site|-demo -demoRoute console-site" "console-services|-demo -demoRoute console-services" "console-billing|-demo -demoRoute console-billing" "console-team|-demo -demoRoute console-team"
 "voice|-demo -demoVoice YES|12" "lock|-demo -demoLock YES")
shoot() {
  dev=$(sim "$1"); label=$2; look=$3
  limit 60 xcrun simctl boot "$dev"; limit 400 xcrun simctl bootstatus "$dev" -b >/dev/null
  limit 30 xcrun simctl status_bar "$dev" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
  limit 180 xcrun simctl install "$dev" "$app"
  limit 30 xcrun simctl ui "$dev" appearance "$look"
  limit 90 xcrun simctl launch "$dev" tw.studiox.console -demo >/dev/null; sleep 45
  for s in "${scenes[@]}"; do IFS='|' read -r name args wait <<< "$s"
    limit 20 xcrun simctl terminate "$dev" tw.studiox.console 2>/dev/null
    limit 60 xcrun simctl launch "$dev" tw.studiox.console $args >/dev/null || { sleep 15; limit 60 xcrun simctl launch "$dev" tw.studiox.console $args >/dev/null || { echo "打不開 $label $name"; continue; }; }
    sleep "${wait:-8}"
    limit 30 xcrun simctl io "$dev" screenshot /tmp/s.png >/dev/null 2>&1 && sips -Z 1100 -s format jpeg -s formatOptions 75 /tmp/s.png --out "$out/$label-$name.jpg" >/dev/null
    xcrun simctl spawn "$dev" launchctl list 2>/dev/null | grep -q studiox || echo "App 不在了：$label $name"
  done
  limit 60 xcrun simctl shutdown "$dev"
}
shoot "iPhone 17" iphone dark
shoot "iPhone 17" iphonelight light
shoot "iPad Pro 13-inch (M5)" ipad dark
ls "$out" | wc -l
