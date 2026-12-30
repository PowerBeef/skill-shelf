#!/bin/zsh
# Makes "release/Skill Shelf <version>.dmg", signed with your Developer ID, for Apple silicon and Intel.
#
#   ./release.sh                     A test version. Nothing leaves this Mac, so other Macs will refuse to open it.
#   ./release.sh --notarize PROFILE  The real one. Sends it to Apple to be checked, then attaches Apple's approval.
#
# PROFILE is a name you choose once, with: xcrun notarytool store-credentials PROFILE
set -euo pipefail
cd "${0:A:h}"

profile="" stamp=--timestamp=none
if [[ "${1:-}" == --notarize ]]; then
  profile="${2:?Give the name of your notarytool profile}" stamp=--timestamp
elif (( $# )); then
  print -u2 "Unknown option: $1"; exit 64
fi
identity=$(security find-identity -v -p codesigning | awk '/"Developer ID Application:/ { print $2; exit }')
[[ -n "$identity" ]] || { print -u2 "There is no Developer ID Application certificate on this Mac."; exit 1 }

swift test --quiet
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
./build.sh --universal "$work/disk"
app="$work/disk/Skill Shelf.app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")

codesign --force --sign "$identity" --options runtime "$stamp" "$app"
codesign --verify --strict --verbose=2 "$app"
ln -s /Applications "$work/disk/Applications"
mkdir -p release
dmg="release/Skill Shelf $version.dmg"
[[ -n "$profile" ]] || dmg="release/Skill Shelf $version test.dmg"
hdiutil create -quiet -ov -fs HFS+ -format UDZO -volname "Skill Shelf" -srcfolder "$work/disk" "$dmg"
codesign --force --sign "$identity" "$stamp" "$dmg"

if [[ -n "$profile" ]]; then
  xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait
  xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose "$dmg"
fi
echo "Made $dmg"
shasum -a 256 "$dmg"
