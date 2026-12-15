#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
product="$(plutil -extract CFBundleName raw Info.plist)"
executable="$(plutil -extract CFBundleExecutable raw Info.plist)"
app="${1:-$PWD/build/$product.app}"
mkdir -p build "$app/Contents/MacOS" "$app/Contents/Resources"
opts=(-O)
if [[ "${CHECK:-0}" == "1" ]]; then opts=(-Onone -D CHECK); fi
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" "${opts[@]}" Sources/*.swift -o "$app/Contents/MacOS/$executable"
cp Info.plist "$app/Contents/Info.plist"
if [[ "${CHECK:-0}" == "1" ]]; then
    cp Tools/Shore.pdf "$app/Contents/Resources/"
    plutil -replace CFBundleIdentifier -string studio.zhijian.PDFReader.checks "$app/Contents/Info.plist"
    plutil -remove CFBundleDocumentTypes "$app/Contents/Info.plist"
fi
cp Resources/*.pdf Resources/Translation.tex Resources/Typesetter.json "$app/Contents/Resources/"
for language in en zh-Hans; do
    plutil -lint "Resources/$language.lproj/Interface.strings"
    ditto "Resources/$language.lproj" "$app/Contents/Resources/$language.lproj"
done
ditto Resources/Typeset "$app/Contents/Resources/Typeset"
if [[ ! -f build/AppIcon.icns || Tools/Icon.swift -nt build/AppIcon.icns ]]; then
    swift Tools/Icon.swift build/AppIcon.iconset
    iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$app/Contents/Resources/"
/usr/bin/codesign -f -s - "$app"
/usr/bin/codesign --verify --strict "$app"
echo "$app"
