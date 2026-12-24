#!/bin/bash
set -e
for f in main.py qml/Main.qml config.json; do
  [ -f "/work/shell/$f" ] || { echo "ERROR: shell/$f is missing from the repository"; exit 1; }
done
apt-get update
apt-get install -y live-build
mkdir /build && cd /build

lb config --distribution trixie --debian-installer none \
  --archive-areas "main contrib non-free-firmware" \
  --apt-recommends false

cat > config/package-lists/slate.list.chroot <<'EOF'
xorg xfce4 xfce4-terminal lightdm lightdm-gtk-greeter
user-setup sudo libpam-systemd dbus-x11 lxpolkit
network-manager network-manager-gnome ca-certificates
pipewire-audio xfce4-pulseaudio-plugin
firmware-linux firmware-iwlwifi firmware-realtek
chromium synaptic abiword gnumeric mousepad
aisleriot gnome-mines gnome-sudoku
calamares calamares-settings-debian
python3 python3-pip python3-venv
python3-pyside6.qtcore python3-pyside6.qtgui python3-pyside6.qtqml
python3-pyside6.qtquick python3-pyside6.qtpdf python3-pyside6.qtsvg
qml6-module-qtquick qml6-module-qtquick-layouts qml6-module-qtquick-window
qml6-module-qtquick-dialogs qml6-module-qtquick-controls
qml6-module-qtquick-templates qml6-module-qtqml-workerscript
qml6-module-qtqml-models qml6-module-qt-labs-folderlistmodel
qt6-svg-plugins libxcb-cursor0 librsvg2-common fonts-inter
python3-xlib python3-dbus python3-gi
wmctrl xdotool pulseaudio-utils power-profiles-daemon light-locker
EOF

APPS=config/includes.chroot/usr/share/applications
mkdir -p $APPS
for app in "ChatGPT https://chatgpt.com" "Claude https://claude.ai"; do
  set -- $app
  printf '[Desktop Entry]\nType=Application\nName=%s\nExec=chromium --app=%s\nIcon=chromium\nCategories=Network;\n' "$1" "$2" > $APPS/$1.desktop
done

mkdir -p config/includes.chroot/opt/slate config/includes.chroot/etc/xdg/autostart
cp -r /work/shell/. config/includes.chroot/opt/slate/

cat > config/includes.chroot/opt/slate/slate-session.sh <<'EOF'
#!/bin/sh
# Start Slate; restore the Xfce panel and desktop if it keeps failing.
sleep 3
xfce4-panel --quit
xfdesktop --quit
for attempt in 1 2 3; do
  python3 /opt/slate/main.py >>"$HOME/.slate.log" 2>&1 && exit 0
  sleep 2
done
xfdesktop &
xfce4-panel &
EOF

cat > config/includes.chroot/etc/xdg/autostart/slate-shell.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Slate Shell
Exec=sh /opt/slate/slate-session.sh
OnlyShowIn=XFCE;
EOF

lb build
cp *.iso /work/
