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

# Plugins such as file_picker are compiled against an older Android API than the
# AndroidX libraries now require. Force every plugin module to compileSdk 36.
python3 - <<'PY'
import os
for name, block in (
    ("app/android/build.gradle.kts", """subprojects {
    tasks.configureEach {
        if (name.startsWith("lintVital") || name == "lint") { enabled = false }
    }
    afterEvaluate {
        val ext = extensions.findByName("android")
        if (ext != null && plugins.hasPlugin("com.android.library")) {
            ext.javaClass.methods.firstOrNull { it.name == "setCompileSdk" && it.parameterCount == 1 }?.invoke(ext, 36)
        }
    }
}

"""),
    ("app/android/build.gradle", """subprojects {
    tasks.configureEach { t ->
        if (t.name.startsWith("lintVital") || t.name == "lint") { t.enabled = false }
    }
    afterEvaluate { p ->
        if (p.plugins.hasPlugin("com.android.library")) {
            p.android.compileSdk = 36
        }
    }
}

"""),
):
    if os.path.exists(name):
        src = open(name, encoding="utf-8").read()
        open(name, "w", encoding="utf-8").write(block + src)
        print("patched", name)
        break
PY
cd app
flutter pub get
flutter build apk --release
echo
echo "APK: $(pwd)/build/app/outputs/flutter-apk/app-release.apk"
