#!/bin/bash
# Packs build/linux/x64/release/bundle for a release: an archive that runs from
# anywhere, and a package for pacman. Run after `flutter build linux --release`.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(sed -n 's/^version: \([0-9.]*\).*/\1/p' pubspec.yaml)
name="Zentro-$version-linux-x64"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p dist "$work/$name"
cp -r build/linux/x64/release/bundle "$work/$name/zentro"
cp linux/packaging/app.zentro.desktop LICENSE NOTICE.md "$work/$name/"
cp assets/branding/zentro-appicon-256.png "$work/$name/app.zentro.png"
tar -C "$work" --owner=0 --group=0 -czf "dist/$name.tar.gz" "$name"
sum=$(sha256sum "dist/$name.tar.gz" | cut -d' ' -f1)
mkdir "$work/pkg"
sed "s/@VERSION@/$version/; s/@SHA256@/$sum/" linux/packaging/PKGBUILD > "$work/pkg/PKGBUILD"
cp "$work/pkg/PKGBUILD" "dist/PKGBUILD"
if command -v makepkg > /dev/null; then
  cp "dist/$name.tar.gz" "$work/pkg/"
  (cd "$work/pkg" && PKGEXT=.pkg.tar.zst PACKAGER='Zentro' makepkg --nodeps --noconfirm)
  cp "$work"/pkg/*.pkg.tar.zst dist/
fi
ls -l dist
