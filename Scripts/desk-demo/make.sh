#!/bin/zsh
# Make Assets/Readme/desk.webp, the README's desk mode animation. Needs Xcode, Blender, and Python with numpy and Pillow.
# 1. simulate.swift moves a simulated case and lets the app's own ClosedCaseDesk work out the pointer, scrolling and spaces.
# 2. render.py renders that case on a desk. Poses already in work/desk-demo/frames are kept: delete it after changing the scene.
# 3. compose.py draws the screen and the captions.
set -euo pipefail
cd -- "${0:A:h}/../.."
work=work/desk-demo
mkdir -p "$work"
# Only desk mode itself, without the app's checks below it in the file.
sed '/^func runClosedCaseDeskChecks/,$d' Sources/AirPointer/Session/ClosedCaseDesk.swift > "$work/ClosedCaseDesk.swift"
xcrun swiftc -swift-version 5 -O "$work/ClosedCaseDesk.swift" Scripts/desk-demo/simulate.swift -o "$work/simulate"
"$work/simulate" "$work/motion.json"
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup --python-exit-code 1 \
  --python Scripts/desk-demo/render.py -- "$work/motion.json" "$work/frames"
python3 Scripts/desk-demo/compose.py "$work/motion.json" "$work/frames" Assets/Readme/desk.webp
