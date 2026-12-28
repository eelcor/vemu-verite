#!/bin/sh
# Bouwt vrtjtag met de JTAG-bibliotheek uit het programmer-project (dat blijft ongewijzigd). Gebruik: bouw.sh [map van FPGAProgrammer] [doel]
cd "$(dirname "$0")" || exit 1
KIT="${1:-$HOME/Documents/Development/fpga_downloader/FPGAProgrammer}/Sources/FPGAProgrammerKit"
DOEL="${2:-$PWD/vrtjtag}"
W=$(mktemp -d) || exit 1
mkdir -p "$W/Sources/vrtjtag" && cp Sources/vrtjtag/main.swift "$W/Sources/vrtjtag/" && cp -R "$KIT" "$W/Sources/FPGAProgrammerKit" || exit 1
cat > "$W/Package.swift" <<'P'
// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "vrtjtag", platforms: [.macOS(.v26)], targets: [
    .target(name: "FPGAProgrammerKit"), .executableTarget(name: "vrtjtag", dependencies: ["FPGAProgrammerKit"])])
P
swift build -c release --package-path "$W" && cp "$W/.build/release/vrtjtag" "$DOEL"; r=$?
rm -rf "$W"; exit $r
