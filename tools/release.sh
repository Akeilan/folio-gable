#!/bin/bash
# 3D Modeler release checks: unit tests, the click-everything audit and desktop-theme runs (source build),
# deb, installed over the last folio-gable and cleanly, settings carried over, the same on the installed package in jammy, nolo and noble. Display :96; full audit under the heavy lock; Wayland quick audit and desktop-theme pass on 24.04.
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"   # this repository, wherever it is checked out (G7-32)
V=$(grep -oP 'project\(Gable VERSION \K[0-9.]+' $R/CMakeLists.txt)
/home/claude/mounts.sh
pgrep -f "Xvfb :96" >/dev/null || { rm -f /tmp/.X96-lock /tmp/.X11-unix/X96; setsid -f Xvfb :96 -screen 0 1600x1000x24 -nolisten tcp </dev/null >/dev/null 2>&1; sleep 1; }
rsync -a --delete --exclude .git --exclude build --exclude build-release $R/ /srv/jammy/src/gable/
echo "== build + unit tests (22.04)"
chroot /srv/jammy bash -c "cd /src/gable && ./packaging/build-deb.sh /src > /tmp/gable_build.log 2>&1; tail -2 /tmp/gable_build.log; ./build-release/gable_tests | tail -1" || exit 1
ls -la /srv/jammy/src/bpss-model_${V}_amd64.deb || exit 1
cp /srv/jammy/src/bpss-model_${V}_amd64.deb /home/claude/out/
run_audit() {  # root binary env...
  local root=$1 bin=$2; shift 2
  chroot $root bash -c "cd /tmp && env DISPLAY=:96 QT_QPA_PLATFORM=xcb HOME=/tmp/gablehome XDG_CONFIG_HOME=/tmp/gablecfg $* timeout 5400 $bin --audit > /tmp/gable_audit.log 2>&1; grep -E '^FAIL|passed, |peak memory' /tmp/gable_audit.log | tail -25"
}
echo "== audit (source build, heavy lock)"
flock /home/claude/.heavy.lock bash -c "$(declare -f run_audit); run_audit /srv/jammy /src/gable/build-release/bpss-model BPSS_THEME=light"
echo "== desktop themes (source build)"
for combo in dark:light dark:dark colour:light colour:dark; do
  echo "-- desktop $combo"
  run_audit /srv/jammy /src/gable/build-release/bpss-model GABLE_DESKTOP_THEME=${combo%%:*} BPSS_THEME=${combo#*:} AUDIT_ONLY=desktoptheme
done
for m in /srv/jammy /srv/nolo /srv/noble; do
  echo "== installed in $m"
  cp /home/claude/out/bpss-model_${V}_amd64.deb /home/claude/suite-debs/folio-gable_2.10.1_amd64.deb $m/tmp/
  # over the last release under the old name (which this replaces), then a clean install; the
  # settings, materials and file-type defaults made under the old name carry over
  flock /home/claude/.dpkg.lock chroot $m bash -c "export DEBIAN_FRONTEND=noninteractive
    dpkg -r bpss folio-studio >/dev/null 2>&1; dpkg -r bpss-model folio-gable >/dev/null 2>&1
    apt-get install -y /tmp/folio-gable_2.10.1_amd64.deb >/dev/null 2>&1
    echo \"before: \$(dpkg-query -W -f='\${Package} \${Version}' folio-gable 2>/dev/null)\"
    apt-get install -y /tmp/bpss-model_${V}_amd64.deb >/tmp/gable_up.log 2>&1 || tail -3 /tmp/gable_up.log
    dpkg -l folio-gable 2>/dev/null | grep -q '^ii' && echo 'FAIL the old package is still installed' || echo 'old package removed: ok'
    dpkg -r bpss-model >/dev/null 2>&1; apt-get install -y /tmp/bpss-model_${V}_amd64.deb >/dev/null 2>&1
    dpkg -l bpss-model | tail -1 | awk '{print \$1, \$3}'
    H=\$(mktemp -d); mkdir -p \$H/.config/Folio \$H/.local/share/Folio/'Folio Gable'/materials
    printf '[General]\\nautosaveMinutes=7\\n' > \$H/.config/Folio/'Folio Gable.conf'
    echo m > \$H/.local/share/Folio/'Folio Gable'/materials/brick.mat
    printf '[Default Applications]\\napplication/x-gable-model=folio-gable.desktop\\n' > \$H/.config/mimeapps.list
    HOME=\$H XDG_CONFIG_HOME=\$H/.config XDG_DATA_HOME=\$H/.local/share DISPLAY=:96 timeout 15 bpss-model >/dev/null 2>&1   # on the X display: Qt's offscreen platform crashes on 24.04 without GL (as 2.10 did)
    grep -q autosaveMinutes=7 \$H/.config/bpss/bpss-model.conf && [ -f \$H/.local/share/bpss/bpss-model/materials/brick.mat ] && echo 'settings and materials carried over: ok' || echo 'FAIL settings or materials not carried over'
    grep -q 'application/x-bpss-model=org.bpss.Model.desktop;' \$H/.config/mimeapps.list && echo 'file-type default moved: ok' || echo \"FAIL file-type default: \$(cat \$H/.config/mimeapps.list)\"
    update-desktop-database /usr/share/applications 2>/dev/null; grep -q 'application/x-bpss-model=org.bpss.Model.desktop' /usr/share/applications/mimeinfo.cache && echo 'MIME handler registered: ok' || echo 'FAIL no MIME handler'"
  # the full click-everything walk runs on the source build above; the installed package gets every scenario
  run_audit $m /usr/bin/bpss-model BPSS_THEME=light AUDIT_QUICK=1
  run_audit $m /usr/bin/bpss-model GABLE_DESKTOP_THEME=colour BPSS_THEME=light AUDIT_ONLY=desktoptheme
done
echo "== Wayland (installed, 24.04)"
cp /home/claude/bpss-suite/tests/wl.sh /srv/noble/tmp/wl.sh && chmod +x /srv/noble/tmp/wl.sh
flock /home/claude/.dpkg.lock chroot /srv/noble bash -c "dpkg -s qt6-wayland weston >/dev/null 2>&1 || apt-get -y install qt6-wayland weston >/dev/null 2>&1"
echo "-- wayland quick audit"
chroot /srv/noble bash -c "cd /tmp && export DISPLAY=:96; HOME=/tmp/gablehome XDG_CONFIG_HOME=/tmp/gablecfg BPSS_THEME=light AUDIT_QUICK=1 timeout 1800 /tmp/wl.sh /usr/bin/bpss-model --audit > /tmp/gable_wl.log 2>&1; grep -E '^FAIL|passed, |peak memory' /tmp/gable_wl.log | tail -25"
for combo in dark:light colour:dark; do
  echo "-- wayland $combo"
  chroot /srv/noble bash -c "cd /tmp && export DISPLAY=:96; HOME=/tmp/gablehome XDG_CONFIG_HOME=/tmp/gablecfg GABLE_DESKTOP_THEME=${combo%%:*} BPSS_THEME=${combo#*:} AUDIT_ONLY=desktoptheme,dark timeout 1800 /tmp/wl.sh /usr/bin/bpss-model --audit > /tmp/gable_wl.log 2>&1; grep -E '^FAIL|passed, |peak memory' /tmp/gable_wl.log | tail -25"
done
