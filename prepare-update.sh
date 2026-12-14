#!/bin/zsh
set -eu
cd -- "${0:A:h}"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)
tag="v${version}"
notes=${1:-}
if [[ -z "$notes" || ! -f "$notes" ]]; then
    print -u2 'Usage: ./prepare-update.sh path/to/release-notes.html (HTML fragment)'
    exit 1
fi
export RADIO_DIAL_GTA_LOGO_DIR="${RADIO_DIAL_GTA_LOGO_DIR:-$PWD/build/GTARadioLocalLogos}"
python3 - "$RADIO_DIAL_GTA_LOGO_DIR" <<'PYTHON'
import json
import sys
from pathlib import Path

logos = Path(sys.argv[1])
stations = json.loads(Path("Resources/GTARadio/stations.json").read_text())
missing = [station["name"] for station in stations
           if not station.get("logoFilename") or not (logos / station["logoFilename"]).is_file()]
if missing:
    raise SystemExit(f"Missing ON DEMAND station artwork in {logos}: {', '.join(missing)}")
PYTHON
/bin/bash -n install.sh
./build.sh --universal
out="$PWD/build/update-$tag"
mkdir -p "$out"
cp appcast.xml "$out/appcast.xml"
ditto -c -k --sequesterRsrc --keepParent "build/Radio Dial.app" "$out/Radio-Dial-macOS.zip"
cp "$notes" "$out/Radio-Dial-macOS.html"
build/sparkle/bin/generate_appcast --account org.radiodial.macos --maximum-deltas 0 --embed-release-notes --download-url-prefix "https://github.com/rogeryeoh49-bot/Radio-DIAL/releases/download/$tag/" "$out"
(
    cd "$out"
    /usr/bin/shasum -a 256 Radio-Dial-macOS.zip > Radio-Dial-macOS.zip.sha256
)
cp install.sh "$out/install.sh"
print "Prepared release files in $out"
print "Attach Radio-Dial-macOS.zip, Radio-Dial-macOS.zip.sha256 and install.sh to draft GitHub Release $tag."
print "After publishing the release and checking the downloads, publish the generated appcast.xml to main."
