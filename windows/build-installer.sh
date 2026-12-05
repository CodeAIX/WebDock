#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")" && pwd)"
output_dir="${1:-$project_dir/publish}"
mkdir -p "$output_dir"
output_dir="$(cd "$output_dir" && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

dotnet publish "$project_dir/QuickDock/QuickDock.csproj" -c Release -o "$stage"
cp "$project_dir/QuickDock/QuickDock.ico" "$project_dir/installer/QuickDock.wxs" "$stage/"
(
    cd "$stage"
    wixl --arch x64 --output QuickDock-1.0.0-windows-x64.msi QuickDock.wxs
)
mv "$stage/QuickDock-1.0.0-windows-x64.msi" "$output_dir/"
