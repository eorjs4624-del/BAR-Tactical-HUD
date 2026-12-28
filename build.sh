#!/bin/sh
set -eu
(cd artwork && x86_64-w64-mingw32-windres --preprocessor=cpp -i launcher.rc -O coff -o ../launcher_windows_amd64.syso)
GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -buildvcs=false -trimpath -ldflags="-s -w -H=windowsgui" -o "BAR-Tactical-HUD-1.24-beta.1-Windows.exe" .
