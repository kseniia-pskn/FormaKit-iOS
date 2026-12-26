#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift test --package-path Modules
if [ -z "${SIMULATOR_ID:-}" ]; then
  SIMULATOR_ID="$(xcrun simctl list devices available -j | python3 -c '
import json,sys
candidates=[]
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if ".iOS-" not in runtime: continue
    version=tuple(map(int,runtime.split(".iOS-")[1].split("-")))
    if version[0]<17: continue
    for device in devices:
        if device["name"].startswith("iPhone"):
            candidates.append((device["state"]=="Booted",version,device["udid"]))
if not candidates:
    sys.exit("Install an iPhone simulator with iOS 17 or later in Xcode.")
print(max(candidates)[-1])
')"
fi
xcodebuild test -project Forma.xcodeproj -scheme Forma -configuration Debug \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" -parallel-testing-enabled NO
