#!/bin/zsh
# Builds Rooms.app, installs it in ~/Applications and opens it.
set -e
cd "${0:a:h}"
FW=(-Xlinker -F/System/Library/PrivateFrameworks -Xlinker -framework -Xlinker SkyLight)
xcrun swift build -c release $FW
A=Rooms.app
[[ -d ~/Pictures/Desktops/Named ]] || xcrun swift tools/name-wallpapers.swift
mkdir -p $A/Contents/MacOS $A/Contents/Resources
cp "$(xcrun swift build -c release --show-bin-path)/Rooms" $A/Contents/MacOS/Rooms
cat > $A/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Rooms</string>
<key>CFBundleIdentifier</key><string>local.oncehuman.rooms</string>
<key>CFBundleExecutable</key><string>Rooms</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
# The Control Centre buttons
xcrun xcodebuild -quiet -project Controls/Controls.xcodeproj -target RoomsControls -configuration Release SYMROOT="$PWD/.build/controls" OBJROOT="$PWD/.build/controls" CODE_SIGNING_ALLOWED=NO build
mkdir -p $A/Contents/PlugIns
ditto .build/controls/Release/RoomsControls.appex $A/Contents/PlugIns/RoomsControls.appex
# Signing with your own certificate lets macOS remember the permission you gave Rooms after a rebuild.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force -s "${ID:--}" --entitlements Controls/Controls.entitlements $A/Contents/PlugIns/RoomsControls.appex
codesign --force -s "${ID:--}" $A
ditto $A ~/Applications/Rooms.app
[[ $1 == --no-open ]] || open ~/Applications/Rooms.app
