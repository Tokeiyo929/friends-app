#!/usr/bin/env bash
set -euo pipefail
udid=$1
bundle=xyz.tuqingyu.friends
folder="$(xcrun simctl get_app_container "$udid" "$bundle" data)/tmp/autotest"
mkdir -p "$folder" smoke
node scripts/build-blog.mjs
mkdir -p "$folder/blog/assets"
cp .wrangler/site/blog/portfolio.json "$folder/blog/"
cp -R .wrangler/site/blog/assets/products "$folder/blog/assets/"
wait_for() {
  for ((i=0; i<720; i++)); do
    [[ -f "$folder/$1" ]] && return 0
    if [[ -f "$folder/done.txt" ]]; then
      cat "$folder/result.txt"
      exit 1
    fi
    sleep 0.25
  done
  echo "Timed out waiting for $1"
  ls -la "$folder"
  exit 1
}

for mode in autoTest autoSmoke; do
  # Let the system's first-boot welcome banner disappear before the first capture.
  if [[ "$mode" == autoSmoke ]]; then sleep 10; fi
  rm -f "$folder"/{ack-*,now-*,result.txt,done.txt}
  xcrun simctl launch --terminate-running-process "$udid" "$bundle" "-$mode" -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
  if [[ "$mode" == autoSmoke ]]; then
    for name in login locked contacts detail friend-edit resume edit add portfolio gallery; do
      wait_for "now-$name"
      xcrun simctl io "$udid" screenshot "smoke/$name.png"
      touch "$folder/ack-$name"
    done
  fi
  wait_for done.txt
  cp "$folder/result.txt" "smoke/$mode.txt"
  cat "smoke/$mode.txt"
  grep -qx PASS "smoke/$mode.txt"
done
