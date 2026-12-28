#!/bin/bash
# Build the complete booth.app (its own Python, libraries and FFmpeg inside) on a Mac. Run by GitHub Actions (rebuilt for 0.46.4).
#   ARCH=arm64|x86_64 build/build_app.sh   (rebuild 2)
set -euo pipefail
ARCH="${ARCH:-$(uname -m)}"
# Built on a Mac of the other kind (an Apple Silicon app on GitHub's Intel Macs when no Apple Silicon Mac is
# free): everything is made the same way, but the app can't be started here, so the start-up tests are replaced
# by a check that every program and library in it is built for $ARCH. The full start-up test then runs on a
# real Apple Silicon Mac.
CROSS=""; [ "$(uname -m)" = "$ARCH" ] || CROSS=1
if [ "$ARCH" = "arm64" ]; then TRIPLE="aarch64-apple-darwin"; FF="arm64/1795207104_9.1"; MINOS="12.0";
else TRIPLE="x86_64-apple-darwin"; FF="amd64/1795212433_9.1"; MINOS="12.0"; fi
PBS_TAG="20261208"
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(dirname "$HERE")"
W="$ROOT/work-$ARCH"; D="$ROOT/dist"; rm -rf "$W"; mkdir -p "$W" "$D"
APP="$W/booth.app"; C="$APP/Contents"; R="$C/Resources"
mkdir -p "$C/MacOS" "$R/bin"

echo "== booth code: the version friends get now"
python3 - "$ROOT/friends.json" "$W" <<'PY'
import json, sys, urllib.request, hashlib, zipfile, io
feed = json.load(open(sys.argv[1]))
data = urllib.request.urlopen(feed["url"]).read()
assert hashlib.sha256(data).hexdigest() == feed["sha256"], "update zip checksum mismatch"
zipfile.ZipFile(io.BytesIO(data)).extractall(sys.argv[2] + "/code")
open(sys.argv[2] + "/VERSION", "w").write(feed["version"])
PY
VER="$(cat "$W/VERSION")"
CODE="$(dirname "$(find "$W/code" -name __init__.py -path '*automulticam/__init__.py' | head -1)")"
mkdir -p "$R/app"; cp -R "$CODE" "$R/app/automulticam"
echo "https://raw.githubusercontent.com/Jeffreywonderland/booth-updates/main/friends.json" > "$R/app/update_url"
echo "   booth $VER"

echo "== Python (python-build-standalone $PBS_TAG, $TRIPLE)"
PFX="https://github.com/astral-sh/python-build-standalone/releases/download/$PBS_TAG"
LINE="$(curl -fsSL "$PFX/SHA256SUMS" | grep -E "cpython-3\.12\.[0-9]+\+$PBS_TAG-$TRIPLE-install_only\.tar\.gz$" | head -1)"
SUM="${LINE%% *}"; NAME="${LINE##* }"
curl -fsSL -o "$W/py.tgz" "$PFX/$NAME"
[ "$(shasum -a 256 "$W/py.tgz" | cut -d' ' -f1)" = "$SUM" ] || { echo "python checksum mismatch"; exit 1; }
tar -xzf "$W/py.tgz" -C "$R"
PY="$R/python/bin/python3"
SITE="$R/python/lib/python3.12/site-packages"
PLAT="macosx_12_0_${ARCH}"
if [ -n "$CROSS" ]; then PIP=(python3 -m pip); python3 -m pip --version >/dev/null 2>&1 || python3 -m ensurepip --upgrade; EXTRA=(--break-system-packages);
else PIP=("$PY" -m pip); EXTRA=(); "$PY" -m pip install -q --no-cache-dir --upgrade pip; fi
"${PIP[@]}" install ${EXTRA[@]+"${EXTRA[@]}"} -q --no-cache-dir --only-binary=:all: --target "$SITE" --upgrade \
   --platform "$PLAT" --platform "macosx_11_0_${ARCH}" --platform "macosx_10_13_universal2" --platform "macosx_10_9_universal2" \
   --platform "macosx_11_0_universal2" --platform "macosx_12_0_universal2" --python-version 3.12 --implementation cp \
   numpy scipy pyobjc-core pyobjc-framework-Cocoa pyobjc-framework-WebKit \
   pyobjc-framework-Vision pyobjc-framework-Quartz pyobjc-framework-CoreML \
   pyobjc-framework-CoreAudio pyobjc-framework-CoreMedia pyobjc-framework-AVFoundation
echo "== slimming"
rm -rf "$R/python/lib/python3.12/test" "$R/python/lib/python3.12/idlelib" "$R/python/lib/python3.12/tkinter" \
       "$R/python/lib/python3.12/turtledemo" "$R/python/lib/python3.12/ensurepip" "$R/python/lib/tcl"* "$R/python/lib/tk"* \
       "$R/python/lib/itcl"* "$R/python/lib/thread"* "$R/python/share" "$R/python/include/tcl"* "$R/python/include/tk"*
find "$R/python" \( -name "tests" -o -name "__pycache__" \) -type d -prune -exec rm -rf {} +
rm -rf "$SITE"/pip "$SITE"/pip-* "$R/python/bin/pip"* "$R/python/bin/idle"* "$R/python/bin/pydoc"*

echo "== FFmpeg 9.1 (martin-riedl.de static builds)"
for tool in ffmpeg ffprobe; do
  url="https://ffmpeg.martin-riedl.de/download/macos/$FF/$tool.zip"
  curl -fsSL -o "$W/$tool.zip" "$url"
  want="$(curl -fsSL "$url.sha256" | grep -Eo '[0-9a-f]{64}' | head -1)"
  [ -z "$want" ] || [ "$(shasum -a 256 "$W/$tool.zip" | cut -d' ' -f1)" = "$want" ] || { echo "$tool checksum mismatch"; exit 1; }
  ditto -x -k "$W/$tool.zip" "$W/x-$tool"
  cp "$(find "$W/x-$tool" -type f -name "$tool" | head -1)" "$R/bin/$tool"; chmod +x "$R/bin/$tool"
done

echo "== app bundle"
cp "$HERE/booth.icns" "$R/booth.icns"; cp "$HERE/bootstrap.py" "$R/bootstrap.py"
sed -e "s#<string>[0-9][0-9.]*</string>\(.*\)#&#" "$HERE/Info.plist" > "$C/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VER" -c "Set :CFBundleShortVersionString $VER" \
    -c "Set :LSMinimumSystemVersion $MINOS" "$C/Info.plist"
INC="$R/python/include/python3.12"
LIB="$(ls "$R/python/lib"/libpython3.12*.dylib | head -1)"
clang -O2 -arch "$ARCH" -mmacosx-version-min="$MINOS" -I "$INC" "$HERE/launcher.c" "$LIB" \
      -Wl,-rpath,@executable_path/../Resources/python/lib -o "$C/MacOS/booth"
OLD="$(otool -L "$C/MacOS/booth" | awk '/libpython/ {print $1}')"
[ -z "$OLD" ] || [ "$OLD" = "@rpath/$(basename "$LIB")" ] || install_name_tool -change "$OLD" "@rpath/$(basename "$LIB")" "$C/MacOS/booth"
otool -L "$C/MacOS/booth" | grep -i python

echo "== signing (ad hoc, so Apple silicon runs every piece)"
find "$R" -type f \( -name "*.so" -o -name "*.dylib" \) -exec codesign --force -s - {} \; 2>/dev/null
for f in "$R/python/bin/python3.12" "$R/bin/ffmpeg" "$R/bin/ffprobe"; do codesign --force -s - "$f"; done
codesign --force -s - "$C/MacOS/booth"
codesign --force -s - "$APP"

B="$C/MacOS/booth"
if [ -n "$CROSS" ]; then
  echo "== built for $ARCH on a $(uname -m) Mac: checking every program and library is $ARCH"
  BAD=0
  while IFS= read -r f; do
    a="$(lipo -archs "$f" 2>/dev/null || true)"
    case " $a " in *" $ARCH "*) ;; *) echo "   not $ARCH: ${f#$R/} ($a)"; BAD=1;; esac
  done < <(find "$C/MacOS" "$R/bin" "$R/python/bin" "$R/python/lib" -type f \( -perm -u+x -o -name "*.so" -o -name "*.dylib" \) -exec sh -c 'file -b "$1" | grep -q Mach-O' _ {} \; -print)
  for m in numpy scipy objc AppKit WebKit Foundation Vision Quartz; do [ -d "$SITE/$m" ] || { echo "   missing: $m"; BAD=1; }; done
  [ -x "$R/bin/ffmpeg" ] && [ -f "$R/app/automulticam/app.py" ] || BAD=1
  codesign --verify --deep "$APP" && echo "   signature ok" || BAD=1
  { if [ "$BAD" = 0 ]; then echo "start-up test: built on an Intel Mac (every part checked: $ARCH). The full start-up test runs on a real Apple Silicon Mac."; else echo "start-up test: FAILED (parts not built for $ARCH)"; fi
    echo "booth $VER"; } > "$D/startup-log-$ARCH.txt"
  cat "$D/startup-log-$ARCH.txt"
  [ "$BAD" = 0 ] || exit 1
else
echo "== smoke tests"
PYTHONPATH="$R/app" BOOTH_CONTENTS="$C" "$B" -c "import numpy, scipy.signal, objc, AppKit, WebKit, Foundation; import automulticam.app, automulticam.launch, automulticam.tandem.api; print('imports ok', numpy.__version__, scipy.__version__)"
"$R/bin/ffmpeg" -hide_banner -version | head -1
( cd "$R/app" && PATH="$R/bin:$PATH" PYTHONPATH="$R/app" "$B" -m automulticam.app --no-browser --port 8799 --port-file "$W/port" > "$W/engine.out" 2>&1 & echo $! > "$W/pid" )
for i in $(seq 1 240); do [ -f "$W/port" ] && break; sleep 0.5; done
echo "engine ready after about $((i / 2)) s"
if ! curl -fsS -D - "http://127.0.0.1:$(cat "$W/port" 2>/dev/null || echo 9)/api/ping" | grep -i "server: booth/$VER"; then
  echo "--- the engine's own output"; cat "$W/engine.out"; exit 1
fi
kill "$(cat "$W/pid")" 2>/dev/null || true
PYTHONPATH="$R/app" "$B" -c "
import numpy as np
from automulticam.tandem.api import match_audio
sr=8000; rng=np.random.default_rng(1); n=sr*60; ref=0.2*rng.standard_normal(n).astype('float32')
for k in range(0, n-400, sr//2): ref[k:k+400]+=rng.uniform(0.5,1.5)*np.hanning(400).astype('float32')*np.sin(np.arange(400)*rng.uniform(0.05,0.4)).astype('float32')
clip=ref[sr*12:sr*42]+0.1*rng.standard_normal(sr*30).astype('float32')
r=match_audio(clip, ref, sr); print('tandem test: offset', r['offset'], 'confidence', r['confidence'])"

echo "== Smart reframe: Apple's person detection"
TP="$(cd "$(dirname "$0")" && pwd)/test_people.py"     # run through -c: a bare script path would open the app
PEOPLE_LOG="$W/people.txt" PATH="$R/bin:$PATH" PYTHONPATH="$R/app" "$B" -c "import runpy, sys; sys.argv=['test_people.py']; runpy.run_path('$TP', run_name='__main__')"

echo "== full start-up test: open booth.app exactly as a double-click would (fresh home folder)"
TH="$W/home"; mkdir -p "$TH"; SUPP="$TH/Library/Application Support/booth"
( cd /; HOME="$TH" "$C/MacOS/booth" > "$W/startup.out" 2>&1 & echo $! > "$W/bpid" )
OK=""
for i in $(seq 1 360); do
  if [ -f "$SUPP/port" ] && curl -fsS "http://127.0.0.1:$(cat "$SUPP/port")/api/ping" >/dev/null 2>&1; then OK=1; break; fi
  sleep 0.5
done
sleep 10
# the window must still be open (booth's own program running bootstrap.py) and nothing may have crashed
if [ -n "$OK" ] && { grep -q "Traceback" "$W/startup.out" || ! pgrep -f "MacOS/booth$" >/dev/null; }; then OK=""; fi
{ if [ -n "$OK" ]; then echo "start-up test: PASSED"; else echo "start-up test: FAILED"; fi
  echo "--- booth's own output"; cat "$W/startup.out"
  echo "--- studio.log"; cat "$SUPP/studio.log" 2>/dev/null; echo "--- processes"; ps ax | grep -i "[b]ooth.app"
  echo "--- person detection test"; cat "$W/people.txt" 2>/dev/null; } > "$D/startup-log-$ARCH.txt" 2>&1
cat "$D/startup-log-$ARCH.txt"
pkill -f "$C/MacOS/booth" 2>/dev/null || true
[ -n "$OK" ] || { echo "booth did not start"; exit 1; }
fi

echo "== zip"
rm -f "$D/booth-mac-$ARCH.zip"
ditto -c -k --keepParent "$APP" "$D/booth-mac-$ARCH.zip"
shasum -a 256 "$D/booth-mac-$ARCH.zip" | cut -d' ' -f1 > "$D/booth-mac-$ARCH.zip.sha256"
echo "$VER" > "$D/booth-mac-$ARCH.version"
if [ -n "$CROSS" ]; then echo "$VER built-on-intel" > "$D/booth-mac-$ARCH.tested"; else echo "$VER apple-silicon-start-up-test" > "$D/booth-mac-$ARCH.tested"; fi
du -sh "$APP" "$D/booth-mac-$ARCH.zip"
