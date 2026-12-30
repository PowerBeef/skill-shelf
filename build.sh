#!/bin/zsh
# Builds "Skill Shelf.app" for this Mac, next to this script or in the folder you give: ./build.sh ~/Desktop
# With --universal it also runs on Intel Macs.
set -euo pipefail
flags=(-c release --product SkillShelf)
if [[ "${1:-}" == --universal ]]; then flags+=(--arch arm64 --arch x86_64); shift; fi
folder="${1:-${0:A:h}}"; folder="${folder:A}"
cd "${0:A:h}"

swift build "${flags[@]}"
app="$folder/Skill Shelf.app"
new="$(mktemp -d)/Skill Shelf.app"
mkdir -p "$folder" "$new/Contents/MacOS" "$new/Contents/Resources"
cp "$(swift build "${flags[@]}" --show-bin-path)/SkillShelf" "$new/Contents/MacOS/"
cp Support/Info.plist "$new/Contents/"
cp Support/AppIcon.icns LICENSE "$new/Contents/Resources/"
codesign --force --sign - "$new"
# The old app only goes once the new one is ready.
rm -rf "$app"
mv "$new" "$app"
echo "Built $app"
