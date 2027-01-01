set windows-shell := ["pwsh", "-NoLogo", "-NoProfile", "-Command"]
set shell := ["bash", "-cu"]

# Show available recipes
default:
    @just --list

# Run Drift / build_runner code generation
gen:
    @{{ if os() == "windows" { "$env:PATH = 'C:\\Users\\User\\develop\\flutter\\bin;' + $env:PATH; dart run build_runner build --delete-conflicting-outputs" } else { "dart run build_runner build --delete-conflicting-outputs" } }}

# Analyze and run all unit and widget tests
test:
    @{{ if os() == "windows" { "$env:PATH = 'C:\\Users\\User\\develop\\flutter\\bin;' + $env:PATH; flutter analyze; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }; flutter test" } else { "flutter analyze && flutter test" } }}

# Build Windows release binary
desktop:
    @{{ if os() == "windows" { "$env:PATH = 'C:\\Users\\User\\develop\\flutter\\bin;C:\\Users\\User\\AppData\\Local\\Microsoft\\WinGet\\Links;' + $env:PATH; flutter build windows --release" } else { "flutter build windows --release" } }}

# Build Linux release binary
linux:
    flutter build linux --release

# Build Android split-per-abi release APK
android-release:
    @{{ if os() == "windows" { "$env:PATH = 'C:\\Users\\User\\develop\\flutter\\bin;C:\\Program Files\\Java\\jdk-21\\bin;' + $env:PATH; $env:JAVA_HOME = 'C:\\Program Files\\Java\\jdk-21'; $env:ANDROID_HOME = 'D:\\.programs\\android-sdk'; flutter build apk --release --split-per-abi" } else { "flutter build apk --release --split-per-abi" } }}

# Install arm64-v8a release APK via adb
android-release-install:
    adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
