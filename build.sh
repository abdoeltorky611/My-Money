#!/usr/bin/env bash
set -euo pipefail

# 0) make sure every file was uploaded to the main page of the repo
missing=""
for f in index.html fonts.css debug.keystore; do [ -f "$f" ] || missing="$missing $f"; done
if [ -n "$missing" ]; then
  echo "::error::MISSING FILES in the repo:$missing  -> upload them to the main page of the repo, then run again"
  echo "Files found here:"; ls -la
  exit 1
fi
ICON=""
if [ -f icon.png ]; then ICON=icon.png; else ICON=$(ls -1 | grep -iE '\.(png|jpe?g|webp)$' | head -1 || true); fi
if [ -z "$ICON" ]; then echo "::warning::icon.png was not found, building with a plain default icon. Upload icon.png and run again to get your picture."; else echo "Using icon file: $ICON"; fi
export ICON

# 1) the web app
mkdir -p www
cp index.html fonts.css www/

# 2) project settings
cat > package.json <<'JSON'
{
  "name": "my-money-1",
  "version": "1.0.0",
  "private": true,
  "dependencies": {
    "@capacitor/core": "^9.1.1",
    "@capacitor/android": "^9.1.1",
    "@capacitor/app": "^9.0.2"
  },
  "devDependencies": { "@capacitor/cli": "^9.1.1" }
}
JSON
cat > capacitor.config.json <<'JSON'
{
  "appId": "com.abdo.mymoney",
  "appName": "My Money 1",
  "webDir": "www",
  "backgroundColor": "#e3efc9",
  "android": { "allowMixedContent": false, "webContentsDebuggingEnabled": false }
}
JSON

# 3) Android project
npm install --no-audit --no-fund
npx cap add android

# 4) launcher icon (adaptive + legacy, every density) made from icon.png
python3 -m venv /tmp/iconenv
/tmp/iconenv/bin/pip install --quiet pillow
RES=android/app/src/main/res /tmp/iconenv/bin/python - <<'PY'
import os
from PIL import Image, ImageDraw
res = os.environ['RES']
src = os.environ.get('ICON', '')
if src:
    big = Image.open(src).convert('RGBA')
    s = min(big.size); l = (big.width - s) // 2; t = (big.height - s) // 2
    big = big.crop((l, t, l + s, t + s)).resize((512, 512), Image.LANCZOS)
else:
    big = Image.new('RGBA', (512, 512), (1, 182, 168, 255))
    d = ImageDraw.Draw(big); d.ellipse((96, 96, 416, 416), fill=(240, 190, 60, 255), outline=(150, 105, 20, 255), width=14)
edge = [big.getpixel((x, y))[:3] for x in (2, big.width - 3) for y in range(0, big.height, 16)] + \
       [big.getpixel((x, y))[:3] for y in (2, big.height - 3) for x in range(0, big.width, 16)]
bg = tuple(sorted(c[i] for c in edge)[len(edge) // 2] for i in range(3))
for d, px in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
    p = os.path.join(res, 'mipmap-' + d); os.makedirs(p, exist_ok=True)
    big.resize((px, px), Image.LANCZOS).save(os.path.join(p, 'ic_launcher.png'))
    m = Image.new('L', (px, px), 0); ImageDraw.Draw(m).ellipse((0, 0, px - 1, px - 1), fill=255)
    r = big.resize((px, px), Image.LANCZOS); r.putalpha(m); r.save(os.path.join(p, 'ic_launcher_round.png'))
    f = px * 108 // 48; c = Image.new('RGBA', (f, f), bg + (255,)); i = int(f * 0.88)
    pic = big.resize((i, i), Image.LANCZOS); c.paste(pic, ((f - i) // 2, (f - i) // 2), pic)
    c.save(os.path.join(p, 'ic_launcher_foreground.png'))
v = os.path.join(res, 'mipmap-anydpi-v26'); os.makedirs(v, exist_ok=True)
xml = ('<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
       '    <background android:drawable="@color/mm_icon_bg"/>\n    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n</adaptive-icon>\n')
for n in ('ic_launcher.xml', 'ic_launcher_round.xml'):
    open(os.path.join(v, n), 'w').write(xml)
vd = os.path.join(res, 'values'); os.makedirs(vd, exist_ok=True)
open(os.path.join(vd, 'mm_colors.xml'), 'w').write('<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="mm_icon_bg">#%02x%02x%02x</color>\n</resources>\n' % bg)
print('icons ok, background', bg, 'source:', src or 'default')
PY
npx cap sync android

# 5) same signing key every time, so a new APK installs over the old one and keeps your data
mkdir -p ~/.android
cp debug.keystore ~/.android/debug.keystore

if [ -n "${SKIP_GRADLE:-}" ]; then echo "skipping gradle"; exit 0; fi

# 6) build
yes | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --licenses > /dev/null || true
cd android
chmod +x gradlew
./gradlew assembleDebug --no-daemon
cd ..
cp android/app/build/outputs/apk/debug/app-debug.apk MyMoney.apk
echo "APK ready: MyMoney.apk"
