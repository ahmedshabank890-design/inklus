# Inklus build environment

How the APK in this report was built. Reproduce it in a fresh codespace; nothing here is secret.

## Machine

- Codespace `inklus-build-96g9www99rvwcxxxr`, created with
  `gh codespace create -R ahmedshabank890-design/ahmed -m standardLinux32gb -b main`
  (4 cores, 16 GB RAM, 32 GB disk). The older NoteFlow codespace does not have the disk for
  Flutter plus the NDK, so this is a separate one.
- Everything lives in the codespace home. Nothing is written to the NoteFlow codespace.

## Toolchain

| Piece | Version | Where |
| --- | --- | --- |
| Flutter | 3.50.0 (tag `3.50.0`, Dart 3.14.0) | `~/flutter` |
| JDK | 21.0.13 (`/usr/local/sdkman/candidates/java/21.0.13.0+2-ms`) | sdkman, preinstalled |
| Android cmdline-tools | 11076708 (latest) | `~/android-sdk/cmdline-tools/latest` |
| Android platform-tools | 37.0.3 | `~/android-sdk/platform-tools` |
| Android platform | android-36 (and android-34, pulled by a plugin) | `~/android-sdk/platforms` |
| Build tools | 36.0.0 | `~/android-sdk/build-tools` |
| NDK | r28c (pulled by `ndkVersion = flutter.ndkVersion`) | `~/android-sdk/ndk` |
| CMake | 3.22.1 (pulled by a plugin with native code) | `~/android-sdk/cmake` |
| Emulator image | `system-images;android-31;google_apis;x86_64` (Android 12, the tablet's version) | `~/android-sdk/system-images` |

The repo pins Flutter 3.50.x in its own CI (`.github/workflows/ci.yml:12`) and needs
AGP 9.1.1 / Kotlin 2.4.0 / Gradle 9.3.1, which Gradle downloads on the first build.

## Commands, in order

```bash
# 1. Flutter SDK
git clone --depth 1 -b 3.50.0 https://github.com/flutter/flutter.git ~/flutter
git config --global --add safe.directory ~/flutter

# 2. Android SDK
mkdir -p ~/android-sdk/cmdline-tools
curl -sSL -o /tmp/cmdtools.zip https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip
unzip -q /tmp/cmdtools.zip -d ~/android-sdk/cmdline-tools
mv ~/android-sdk/cmdline-tools/cmdline-tools ~/android-sdk/cmdline-tools/latest

export PATH=$HOME/flutter/bin:$HOME/android-sdk/cmdline-tools/latest/bin:$HOME/android-sdk/platform-tools:$PATH
export JAVA_HOME=/usr/local/sdkman/candidates/java/21.0.13.0+2-ms

yes | sdkmanager --licenses
sdkmanager "platform-tools" "platforms;android-36" "build-tools;36.0.0"
sdkmanager "emulator" "system-images;android-31;google_apis;x86_64"

flutter config --android-sdk $HOME/android-sdk --jdk-dir $JAVA_HOME

# 3. The app
git clone --depth 1 https://github.com/Pedroj-64/inklus ~/inklus
cd ~/inklus
flutter pub get
flutter build apk --debug          # what the project's CI runs

# 4. Result
# ~/inklus/build/app/outputs/flutter-apk/app-debug.apk
sha256sum ~/inklus/build/app/outputs/flutter-apk/app-debug.apk
```

The first build takes about ten minutes because it downloads Gradle 9.3.1, AGP 9.1.1,
Kotlin 2.4.0, the NDK r28c (about 2.5 GB) and CMake. Later builds take a minute or two.

## Variants

- `flutter build apk --debug` gives one APK with every ABI, so it installs on the x86_64
  emulator and on the tablet's arm64. Debug is not optimised and is large.
- `flutter build apk --release --target-platform android-arm64` gives the arm64 release APK the
  project ships (48.8 MB upstream). Release signing falls back to the debug key unless
  `android/key.properties` exists; nothing in the repo needs a key to build.
- `--dart-define=INKLUS_LITE=true` builds the "lite" variant with handwriting recognition
  removed, about 17 MB smaller.

## Emulator

```bash
echo no | avdmanager create avd -n inklus31 -k "system-images;android-31;google_apis;x86_64" -d pixel_tablet
emulator -avd inklus31 -no-window -no-audio -no-boot-anim -gpu swiftshader_indirect &
adb wait-for-device
adb install -r ~/inklus/build/app/outputs/flutter-apk/app-debug.apk
adb shell monkey -p com.inklus.inklus -c android.intent.category.LAUNCHER 1
```

## What the build needs that is not in the repo

Nothing secret. No `google-services.json`, no API key, no keystore. Google Drive backup is
optional and stays off until the user connects it. The OAuth client for Google Sign-In is tied to
the application id `com.inklus.inklus` plus the signing SHA-1, so a locally signed build cannot
use Drive sign-in unless that fingerprint is added to the Google Cloud project.
