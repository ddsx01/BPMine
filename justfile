set windows-shell := ["pwsh", "-NoLogo", "-NoProfile", "-Command"]
set shell := ["bash", "-cu"]

# Show available recipes
default:
    @just --list

# Install global Go CLI tools (sqlc, gogio)
tools:
    go install github.com/sqlc-dev/sqlc/cmd/sqlc@latest
    go install gioui.org/cmd/gogio@latest

# Generate sqlc Go code from internal/db/queries
sqlc:
    sqlc generate

# Run unit tests and verify CGO-free Linux cross-compilation of core packages
test:
    @{{ if os() == "windows" { "$go = (Get-Command go -ErrorAction SilentlyContinue)?.Source; if (-not $go) { $go = \"$env:USERPROFILE\\go\\pkg\\mod\\golang.org\\toolchain@v0.0.1-go1.27.3.windows-amd64\\bin\\go.exe\" }; & $go test ./...; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }; $env:CGO_ENABLED='0'; $env:GOOS='linux'; $env:GOARCH='amd64'; & $go build ./internal/app ./internal/audio/... ./internal/cache ./internal/config ./internal/db/... ./internal/imgcache ./internal/local ./internal/logbuf ./internal/platform ./internal/player ./internal/providers/..." } else { "go test ./... && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build ./internal/app ./internal/audio/... ./internal/cache ./internal/config ./internal/db/... ./internal/imgcache ./internal/local ./internal/logbuf ./internal/platform ./internal/player ./internal/providers/..." } }}

# Run live integration tests against external APIs
test-integration:
    @{{ if os() == "windows" { "$go = (Get-Command go -ErrorAction SilentlyContinue)?.Source; if (-not $go) { $go = \"$env:USERPROFILE\\go\\pkg\\mod\\golang.org\\toolchain@v0.0.1-go1.27.3.windows-amd64\\bin\\go.exe\" }; & $go test -tags=integration -v ./internal/providers/..." } else { "go test -tags=integration -v ./internal/providers/..." } }}

# Download Windows x86_64 libmpv-2.dll into .local/bin/
fetch-mpv:
    @{{ if os() == "windows" { "New-Item -ItemType Directory -Force -Path .local/bin | Out-Null; $rel = Invoke-RestMethod 'https://api.github.com/repos/shinchiro/mpv-winbuild-cmake/releases/latest'; $asset = $rel.assets | Where-Object { $_.name -match '^mpv-dev-x86_64-.*\\.7z$' } | Select-Object -First 1; if (-not $asset) { throw 'mpv-dev-x86_64 asset not found' }; $tmp = '.local/mpv-dev.7z'; Write-Host ('Downloading ' + $asset.name); Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $tmp; $seven = 'D:\\.programs\\7-Zip\\7z.exe'; if (-not (Test-Path $seven)) { $seven = (Get-Command 7z -ErrorAction SilentlyContinue).Source }; if (-not $seven) { throw '7z.exe not found' }; & $seven e -y $tmp '-o.local/bin' libmpv-2.dll; Remove-Item -Force $tmp" } else { "echo 'On Linux, install libmpv2 / libmpv-dev via your package manager.'" } }}

# Build desktop binary (Windows with console for slog logs)
desktop:
    @{{ if os() == "windows" { "$go = (Get-Command go -ErrorAction SilentlyContinue)?.Source; if (-not $go) { $go = \"$env:USERPROFILE\\go\\pkg\\mod\\golang.org\\toolchain@v0.0.1-go1.27.3.windows-amd64\\bin\\go.exe\" }; New-Item -ItemType Directory -Force -Path .local/bin | Out-Null; & $go build -ldflags '-s -w' -o .local/bin/bpmine.exe ./cmd/desktop" } else { "mkdir -p .local/bin && go build -ldflags '-s -w' -o .local/bin/bpmine ./cmd/desktop" } }}

# Build release desktop binary (Windows without console)
release:
    @{{ if os() == "windows" { "$go = (Get-Command go -ErrorAction SilentlyContinue)?.Source; if (-not $go) { $go = \"$env:USERPROFILE\\go\\pkg\\mod\\golang.org\\toolchain@v0.0.1-go1.27.3.windows-amd64\\bin\\go.exe\" }; New-Item -ItemType Directory -Force -Path dist | Out-Null; & $go build -ldflags '-s -w -H=windowsgui' -o dist/bpmine.exe ./cmd/desktop" } else { "mkdir -p dist && go build -ldflags '-s -w' -o dist/bpmine ./cmd/desktop" } }}

# Build Android AAR via gogio and assemble debug APK
android:
    @{{ if os() == "windows" { "$goBin = \"$env:USERPROFILE\\go\\pkg\\mod\\golang.org\\toolchain@v0.0.1-go1.27.3.windows-amd64\\bin\"; if (-not (Get-Command go -ErrorAction SilentlyContinue) -and (Test-Path $goBin)) { $env:PATH = \"$goBin;$env:PATH\" }; $env:JAVA_HOME = 'C:\\Program Files\\Java\\jdk-21'; $env:PATH = \"$env:JAVA_HOME\\bin;$env:PATH\"; $env:ANDROID_HOME = 'D:\\.programs\\android-sdk'; $ndk = Get-ChildItem 'D:\\.programs\\android-sdk\\ndk' -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1; if ($ndk) { $env:ANDROID_NDK_HOME = $ndk.FullName }; New-Item -ItemType Directory -Force -Path android/app/libs | Out-Null; gogio -target android -buildmode archive -arch arm64,amd64 -ldflags '-s -w' -o android/app/libs/bpmine.aar ./cmd/android; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }; Push-Location android; $gradle = 'D:\\.programs\\gradle-8.13\\bin\\gradle.bat'; if (-not (Test-Path $gradle)) { $gradle = '.\\gradlew.bat' }; & $gradle assembleDebug; $rc = $LASTEXITCODE; Pop-Location; exit $rc" } else { "mkdir -p android/app/libs && gogio -target android -buildmode archive -arch arm64,amd64 -ldflags '-s -w' -o android/app/libs/bpmine.aar ./cmd/android && (cd android && ./gradlew assembleDebug)" } }}

# Build Android AAR via gogio and assemble R8-minified release APK
android-release:
    @{{ if os() == "windows" { "$goBin = \"$env:USERPROFILE\\go\\pkg\\mod\\golang.org\\toolchain@v0.0.1-go1.27.3.windows-amd64\\bin\"; if (-not (Get-Command go -ErrorAction SilentlyContinue) -and (Test-Path $goBin)) { $env:PATH = \"$goBin;$env:PATH\" }; $env:JAVA_HOME = 'C:\\Program Files\\Java\\jdk-21'; $env:PATH = \"$env:JAVA_HOME\\bin;$env:PATH\"; $env:ANDROID_HOME = 'D:\\.programs\\android-sdk'; $ndk = Get-ChildItem 'D:\\.programs\\android-sdk\\ndk' -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1; if ($ndk) { $env:ANDROID_NDK_HOME = $ndk.FullName }; New-Item -ItemType Directory -Force -Path android/app/libs | Out-Null; gogio -target android -buildmode archive -arch arm64,amd64 -ldflags '-s -w' -o android/app/libs/bpmine.aar ./cmd/android; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }; Push-Location android; $gradle = 'D:\\.programs\\gradle-8.13\\bin\\gradle.bat'; if (-not (Test-Path $gradle)) { $gradle = '.\\gradlew.bat' }; & $gradle assembleRelease; $rc = $LASTEXITCODE; Pop-Location; exit $rc" } else { "mkdir -p android/app/libs && gogio -target android -buildmode archive -arch arm64,amd64 -ldflags '-s -w' -o android/app/libs/bpmine.aar ./cmd/android && (cd android && ./gradlew assembleRelease)" } }}

# Install debug arm64-v8a APK via adb
android-install:
    adb install -r android/app/build/outputs/apk/debug/app-arm64-v8a-debug.apk

# Install release arm64-v8a APK via adb
android-release-install:
    adb install -r android/app/build/outputs/apk/release/app-arm64-v8a-release.apk
