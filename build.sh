#!/bin/zsh
set -eu
cd -- "${0:A:h}"

sparkle="$PWD/build/sparkle"
if [[ ! -d "$sparkle/Sparkle.framework" ]]; then
    mkdir -p "$sparkle"
    curl -fL --retry 2 https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-2.10.1.tar.xz -o "$sparkle/Sparkle.tar.xz"
    print '1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27  '"$sparkle/Sparkle.tar.xz" | shasum -a 256 -c -
    tar -xJf "$sparkle/Sparkle.tar.xz" -C "$sparkle"
fi
flags=(-F "$sparkle" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
arch="$(uname -m)"
universal=0
debug=0
isolated_test=1
usage_url="${RADIO_DIAL_USAGE_URL-https://radio-dial-usage.rogeryeoh49.workers.dev/v1/playback}"
for option in "$@"; do
    case "$option" in
        --universal) universal=1 ;;
        --debug) debug=1 ;;
        --isolated-test) isolated_test=1 ;;
        *) print -u2 -- "Unknown build option: $option"; exit 2 ;;
    esac
done
app="$PWD/build/Radio Dial.app"
if (( isolated_test )); then
    app="$PWD/build/bilibili-dev/Radio-DIAL Bilibili Dev.app"
    flags+=(-D RADIO_DIAL_ISOLATED_TEST)
    usage_url=""
fi
mkdir -p "$app/Contents/Frameworks" "$app/Contents/MacOS" "$app/Contents/Resources"
rm -rf "$app/Contents/Frameworks/Sparkle.framework"
ditto "$sparkle/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
if (( debug )); then
    flags+=(-Onone -g -D DEBUG)
else
    flags+=(-O)
    if [[ -n $usage_url && ! $usage_url =~ '^https://[^/?#@[:space:]]+(/[^?#[:space:]]*)?$' ]]; then
        print -u2 -- "RADIO_DIAL_USAGE_URL must be an HTTPS endpoint without credentials, query, or fragment."
        exit 2
    fi
fi
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
icon="$scratch/RadioDial.icon"
mkdir -p "$icon/Assets" "$scratch/compiled-icon"
cp Resources/AppIcon/Appearance.json "$icon/icon.json"
iconutil --convert iconset --output "$scratch/light.iconset" RadioDial.icns
# Preserve the existing light Icon Composer layer. Use the new dark artwork as supplied.
sips --cropToHeightWidth 836 836 --cropOffset 93 94 \
    "$scratch/light.iconset/icon_512x512@2x.png" --out "$icon/Assets/Light.png" >/dev/null
sips --resampleHeightWidth 1024 1024 "$icon/Assets/Light.png" >/dev/null
cp Resources/AppIcon/Radio-DIAL-Dark-TrueBlack-Silver-Grille.png "$icon/Assets/Dark.png"
xcrun actool --compile "$scratch/compiled-icon" --platform macosx --minimum-deployment-target 14.0 \
    --app-icon RadioDial --output-partial-info-plist "$scratch/icon-info.plist" "$icon"

if (( universal )); then
    for arch in arm64 x86_64; do
        swiftc -target "$arch-apple-macosx14.0" Sources/*.swift "${flags[@]}" -o "$scratch/$arch"
    done
    lipo -create "$scratch/arm64" "$scratch/x86_64" -output "$app/Contents/MacOS/Radio Dial"
else
    swiftc -target "$arch-apple-macosx14.0" Sources/*.swift "${flags[@]}" -o "$app/Contents/MacOS/Radio Dial"
fi
cp Info.plist "$app/Contents/Info.plist"
if (( ! debug )) && [[ -n $usage_url ]]; then
    /usr/bin/plutil -insert RadioDialUsageStatisticsURL -string "$usage_url" "$app/Contents/Info.plist"
fi
plugin="$app/Contents/PlugIns/RadioDialDockIcon.docktileplugin"
mkdir -p "$plugin/Contents/MacOS"
plugin_flags=()
if (( isolated_test )); then plugin_flags+=(-D RADIO_DIAL_ISOLATED_TEST); fi
if (( debug )); then plugin_flags+=(-D DEBUG); fi
if (( universal )); then
    for plugin_arch in arm64 x86_64; do
        swiftc -target "$plugin_arch-apple-macosx14.0" -emit-library -module-name RadioDialDockIcon \
            "${plugin_flags[@]}" Sources/AppIconAsset.swift Sources/DockIconPlugIn/DockIconPlugIn.swift \
            -o "$scratch/DockIcon-$plugin_arch"
    done
    lipo -create "$scratch/DockIcon-arm64" "$scratch/DockIcon-x86_64" -output "$plugin/Contents/MacOS/RadioDialDockIcon"
else
    swiftc -target "$arch-apple-macosx14.0" -emit-library -module-name RadioDialDockIcon \
        "${plugin_flags[@]}" Sources/AppIconAsset.swift Sources/DockIconPlugIn/DockIconPlugIn.swift \
        -o "$plugin/Contents/MacOS/RadioDialDockIcon"
fi
cp Sources/DockIconPlugIn/Info.plist "$plugin/Contents/Info.plist"
/usr/bin/plutil -replace NSDockTilePlugIn -string RadioDialDockIcon.docktileplugin "$app/Contents/Info.plist" 2>/dev/null ||
    /usr/bin/plutil -insert NSDockTilePlugIn -string RadioDialDockIcon.docktileplugin "$app/Contents/Info.plist"
cp recognize.py "$app/Contents/Resources/recognize.py"
rm -f "$app/Contents/Resources/VI-radio-selection.wav" "$app/Contents/Resources/VI-radio-selection.mp3"
cp Resources/VI-radio-selection.mov "$app/Contents/Resources/"

cp Resources/SelfRadio.png "$app/Contents/Resources/SelfRadio.png"
ditto Resources/About "$app/Contents/Resources/About"
ditto Resources/zh-Hans.lproj "$app/Contents/Resources/zh-Hans.lproj"
ditto Resources/VISounds "$app/Contents/Resources/VISounds"
mkdir -p "$app/Contents/Resources/AppIcon"
cp Resources/AppIcon/Radio-DIAL-*.png "$app/Contents/Resources/AppIcon/"
cp Resources/Tracker.svg "$app/Contents/Resources/"
gta_resources="$app/Contents/Resources/GTARadio"
rm -rf "$gta_resources"
ditto Resources/Bilibili "$app/Contents/Resources/Bilibili"
ditto Resources/GTARadio "$gta_resources"
# Use locally supplied artwork when available, including for ordinary local builds.
logo_dir="${RADIO_DIAL_GTA_LOGO_DIR-$PWD/build/GTARadioLocalLogos}"
if [[ -z ${RADIO_DIAL_GTA_LOGO_DIR:-} && ! -d "$logo_dir" ]]; then
    logo_dir="$PWD/Resources/GTARadioLocalLogos"
fi
if [[ -n ${RADIO_DIAL_GTA_LOGO_DIR:-} || -d "$logo_dir" ]]; then
    ditto "$logo_dir" "$gta_resources/Logos"
fi
cp "$scratch/compiled-icon/Assets.car" "$app/Contents/Resources/Assets.car"
cp Resources/Punctum-Regular.ttf Resources/Punctum-OFL.txt Resources/BarlowCondensed-Regular.ttf Resources/BarlowCondensed-SemiBold.ttf Resources/Barlow-Regular.ttf Resources/Barlow-OFL.txt "$app/Contents/Resources/"
cp RadioDial.icns "$app/Contents/Resources/RadioDial.icns"
# Use the same local signing identity across builds to preserve macOS permissions.
codesign --force --deep --sign "${RADIO_DIAL_SIGN_IDENTITY:--}" "$app"
printf '%s\n' "$app"
