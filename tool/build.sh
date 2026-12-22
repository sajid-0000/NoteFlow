#!/usr/bin/env bash
# Builds the NoteFlow release APK. Run from the project root (the folder with pubspec.yaml).
# Needs: Flutter 3.22+ (flutter doctor must be green for Android).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
rm -rf app
flutter create --org com.noteflow --platforms=android --project-name noteflow app
rm -rf app/lib app/test app/pubspec.yaml
cp -r lib app/lib
cp pubspec.yaml app/pubspec.yaml
python3 - <<'PY'
import re
p = "app/android/app/src/main/AndroidManifest.xml"
s = open(p, encoding="utf-8").read()
if "android.permission.INTERNET" not in s:
    s = s.replace("<application", '<uses-permission android:name="android.permission.INTERNET"/>\n    <application', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="NoteFlow"', s, count=1)
open(p, "w", encoding="utf-8").write(s)
PY
cd app
flutter pub get
flutter build apk --release
echo
echo "APK: $(pwd)/build/app/outputs/flutter-apk/app-release.apk"
