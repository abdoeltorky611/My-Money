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
  "name": "my-money",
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
  "backgroundColor": "#09b1a6",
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
# 4a) version: every build gets a higher versionCode (the GitHub run number) so it always installs as an update, data kept
python3 - <<'PY'
import os, re
p = 'android/app/build.gradle'; g = open(p).read()
n = int(os.environ.get('GITHUB_RUN_NUMBER', '1') or 1) + 18
g2 = re.sub(r'versionCode\s+\d+', 'versionCode %d' % n, g)
g2 = re.sub(r'versionName\s+"[^"]*"', 'versionName "1.%d.0"' % n, g2)
assert g2 != g or ('versionCode %d' % n) in g, 'versionCode line not found'
open(p, 'w').write(g2); print('versionCode', n)
PY
# 4b) startup screen: the animated video (inside index.html) replaces the static splash.
#     The native splash is only a plain teal screen with no icon, same colour as the video, so nothing flashes before it.
RES=android/app/src/main/res python3 - <<'PY'
import os, re, struct, zlib
res = os.environ['RES']
def png1(rgb):
    raw = b'\x00' + bytes(rgb)
    chunk = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', 1, 1, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b'')
teal = (0x09, 0xb1, 0xa6)
n = 0
for d in os.listdir(res):
    f = os.path.join(res, d, 'splash.png')
    if d.startswith('drawable') and os.path.isfile(f):
        open(f, 'wb').write(png1(teal)); n += 1
vd = os.path.join(res, 'values')
open(os.path.join(vd, 'mm_splash.xml'), 'w').write('<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="mm_splash_bg">#09b1a6</color>\n</resources>\n')
dd = os.path.join(res, 'drawable'); os.makedirs(dd, exist_ok=True)
open(os.path.join(dd, 'mm_splash_blank.xml'), 'w').write('<?xml version="1.0" encoding="utf-8"?>\n<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">\n    <solid android:color="#00000000"/>\n    <size android:width="1dp" android:height="1dp"/>\n</shape>\n')
sp = os.path.join(vd, 'styles.xml'); x = open(sp).read()
if 'windowSplashScreenBackground' not in x:
    x2 = x.replace('<item name="android:background">@drawable/splash</item>', '<item name="android:background">@drawable/splash</item>\n        <item name="windowSplashScreenBackground">@color/mm_splash_bg</item>\n        <item name="windowSplashScreenAnimatedIcon">@drawable/mm_splash_blank</item>')
    assert x2 != x, 'launch theme not found in styles.xml'
    open(sp, 'w').write(x2)
print('native splash: plain teal, no icon (%d splash images replaced)' % n)
PY

# 4c) printing / "save as PDF": Android WebView has no window.print(), so give the page a native bridge (window.AndroidPrint)
#     that opens the system print screen (it has "Save as PDF", printers, share).
JAVA_DIR=android/app/src/main/java/com/abdo/mymoney
mkdir -p "$JAVA_DIR"
cat > "$JAVA_DIR/PrintBridge.java" <<'JAVA'
package com.abdo.mymoney;

import android.app.Activity;
import android.content.Context;
import android.print.PrintAttributes;
import android.print.PrintDocumentAdapter;
import android.print.PrintManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

public class PrintBridge {
    private final Activity act;
    private WebView keep;

    public PrintBridge(Activity a) { act = a; }

    @JavascriptInterface
    public boolean ready() { return true; }

    @JavascriptInterface
    public void print(final String html, final String title) {
        act.runOnUiThread(new Runnable() {
            @Override public void run() {
                try {
                    final String name = (title == null || title.trim().isEmpty()) ? "My money" : title.replaceAll("[\\\\/:*?\"<>|]", " ").trim();
                    final WebView wv = new WebView(act);
                    keep = wv;
                    WebSettings s = wv.getSettings();
                    s.setJavaScriptEnabled(true);
                    s.setAllowFileAccess(false);
                    s.setLoadWithOverviewMode(false);
                    float d = act.getResources().getDisplayMetrics().density;
                    int w = (int) (794 * d), h = (int) (1123 * d);
                    wv.measure(android.view.View.MeasureSpec.makeMeasureSpec(w, android.view.View.MeasureSpec.EXACTLY), android.view.View.MeasureSpec.makeMeasureSpec(h, android.view.View.MeasureSpec.EXACTLY));
                    wv.layout(0, 0, w, h);
                    wv.setWebViewClient(new WebViewClient() {
                        @Override public void onPageFinished(final WebView view, String url) {
                            view.postDelayed(new Runnable() {
                                @Override public void run() {
                                    try {
                                        PrintManager pm = (PrintManager) act.getSystemService(Context.PRINT_SERVICE);
                                        PrintDocumentAdapter ad = view.createPrintDocumentAdapter(name);
                                        pm.print(name, ad, new PrintAttributes.Builder().setMediaSize(PrintAttributes.MediaSize.ISO_A4).build());
                                    } catch (Throwable t) { }
                                }
                            }, 700);
                        }
                    });
                    wv.loadDataWithBaseURL("https://localhost/", html, "text/html", "UTF-8", null);
                } catch (Throwable t) { }
            }
        });
    }
}
JAVA
cat > "$JAVA_DIR/MainActivity.java" <<'JAVA'
package com.abdo.mymoney;

import android.os.Bundle;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        try { getBridge().getWebView().addJavascriptInterface(new PrintBridge(this), "AndroidPrint"); } catch (Throwable t) { }
    }
}
JAVA
echo "native print bridge written"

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
