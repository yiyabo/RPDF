#!/usr/bin/env bash
set -euo pipefail
out=out
pkg=out/debian
mkdir -p "$pkg"/{DEBIAN,usr/bin,usr/share/{applications,icons/hicolor/256x256/apps,doc/rpdf}} out/RPDF
install -m755 native/target/release/rpdf "$pkg/usr/bin/rpdf"
install -m644 native/icons/icon.png "$pkg/usr/share/icons/hicolor/256x256/apps/rpdf.png"
install -m644 dist/notices.txt "$pkg/usr/share/doc/rpdf/NOTICES.txt"
install -m644 ../LICENSE "$pkg/usr/share/doc/rpdf/copyright"
cat > "$pkg/usr/share/applications/rpdf.desktop" <<'ENTRY'
[Desktop Entry]
Type=Application
Name=RPDF
Comment=Read and annotate PDFs
Comment[zh_CN]=阅读与标注 PDF 文档
Exec=rpdf %F
Icon=rpdf
Terminal=false
Categories=Office;Viewer;
MimeType=application/pdf;
StartupNotify=true
ENTRY
cat > "$pkg/DEBIAN/control" <<'CONTROL'
Package: rpdf
Version: 2.6.0
Section: office
Priority: optional
Architecture: amd64
Maintainer: yiyabo <129351686+yiyabo@users.noreply.github.com>
Depends: libwebkit2gtk-4.1-0 (>= 2.48), libgtk-3-0t64, libayatana-appindicator3-1, libdbus-1-3, libc6 (>= 2.39), libssl3t64
Recommends: gnome-keyring, fonts-noto-cjk
Suggests: texlive-xetex, texlive-lang-chinese, texlive-latex-extra, texlive-fonts-recommended, tex-gyre, fonts-texgyre, lmodern
Homepage: https://github.com/yiyabo/RPDF
Description: Bilingual PDF reader with annotations and optional AI
CONTROL
deb="$out/RPDF-2.6.0-Linux-amd64.deb"
dpkg-deb --root-owner-group --build "$pkg" "$deb"
cp -p native/target/release/rpdf ../LICENSE dist/notices.txt out/RPDF/
tar -C out -czf "$out/RPDF-2.6.0-Linux-x64.tar.gz" RPDF
if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
    sudo apt-get install -y "./$deb"
    cmp /usr/bin/rpdf native/target/release/rpdf
    dbus-run-session -- xvfb-run -a -s "-screen 0 1280x850x24" bash -ec '
      rpdf & pid=$!
      sleep 6
      kill -0 "$pid"
      /usr/bin/python3 tools/window-check.py xvfb
      kill "$pid"
      echo "Installed RPDF process started"
    '
    sudo dpkg --remove rpdf
fi
