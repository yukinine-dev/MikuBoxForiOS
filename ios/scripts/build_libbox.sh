#!/usr/bin/env bash
# Builds Libbox.xcframework (sing-box core for iOS) into ios/Frameworks/.
# Needs macOS + Xcode, Go (see sing-box/go.mod), and the SagerNet gomobile fork.
set -euo pipefail
cd "$(dirname "$0")/../.."

[ -f sing-box/go.mod ] || git submodule update --init --depth 1 sing-box

export PATH="$(go env GOPATH)/bin:$PATH"
go install github.com/sagernet/gomobile/cmd/gomobile@v0.1.12
go install github.com/sagernet/gomobile/cmd/gobind@v0.1.12
gomobile init

pushd sing-box >/dev/null
# upstream helper: builds Libbox.xcframework for iOS/macOS/tvOS (tags are the upstream "apple" set)
go run ./cmd/internal/build_libbox -target apple -platform ios
popd >/dev/null

mkdir -p ios/Frameworks
rm -rf ios/Frameworks/Libbox.xcframework
mv sing-box/Libbox.xcframework ios/Frameworks/
echo "OK: ios/Frameworks/Libbox.xcframework"
