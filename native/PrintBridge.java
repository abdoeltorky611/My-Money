package com.abdo.mymoney;

import android.app.Activity;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.print.PrintAttributes;
import android.print.PrintDocumentAdapter;
import android.print.PrintManager;
import android.provider.MediaStore;
import android.util.Base64;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.OutputStream;

/**
 * Native helpers for the web app (window.AndroidPrint):
 *  - print(html, title)            : system print screen (Save as PDF / printers)
 *  - pdf(docsJson, title, share)   : builds a real PDF file from HTML pages, saves it in Downloads/My Money, opens the share sheet
 *  - saveBegin / saveChunk / saveEnd : saves any file of any size (sent in base64 pieces) into Downloads/My Money
 */
public class PrintBridge {
    private final Activity act;
    private final WebView main;
    private WebView keep;

    private File saveFile;
    private FileOutputStream saveOut;
    private String saveName, saveMime;

    public PrintBridge(Activity a, WebView mainView) { act = a; main = mainView; }

    @JavascriptInterface
    public boolean ready() { return true; }

    private static String clean(String s, String def) {
        if (s == null) return def;
        String t = s.replaceAll("[\\\\/:*?\"<>|\\r\\n]", " ").trim();
        return t.isEmpty() ? def : t;
    }

    private void cb(final String kind, final boolean ok, final String name, final boolean shared, final String err) {
        try {
            JSONObject o = new JSONObject();
            o.put("k", kind); o.put("ok", ok); o.put("name", name == null ? "" : name); o.put("shared", shared); o.put("err", err == null ? "" : err);
            final String js = "window.__mmNative&&window.__mmNative(" + o.toString() + ")";
            act.runOnUiThread(new Runnable() { @Override public void run() { try { main.evaluateJavascript(js, null); } catch (Throwable t) { } } });
        } catch (Throwable t) { }
    }

    /* ---------- system print screen ---------- */
    @JavascriptInterface
    public void print(final String html, final String title) {
        act.runOnUiThread(new Runnable() {
            @Override public void run() {
                try {
                    final String name = clean(title, "My money");
                    final WebView wv = new WebView(act);
                    keep = wv;
                    WebSettings s = wv.getSettings();
                    s.setJavaScriptEnabled(true);
                    s.setAllowFileAccess(false);
                    float d = act.getResources().getDisplayMetrics().density;
                    int w = (int) (794 * d), h = (int) (1123 * d);
                    wv.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY));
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

    /* ---------- save any file to Downloads/My Money, optionally share it ---------- */
    private File cacheDir() {
        File d = new File(act.getCacheDir(), "share");
        if (!d.exists()) d.mkdirs();
        return d;
    }

    private void copyToDownloads(File src, String name, String mime) throws Exception {
        OutputStream os = null; FileInputStream in = new FileInputStream(src);
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                ContentValues v = new ContentValues();
                v.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
                v.put(MediaStore.MediaColumns.MIME_TYPE, mime);
                v.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/My Money");
                v.put(MediaStore.MediaColumns.IS_PENDING, 1);
                Uri uri = act.getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v);
                if (uri == null) throw new Exception("no uri");
                os = act.getContentResolver().openOutputStream(uri);
                byte[] buf = new byte[65536]; int n;
                while ((n = in.read(buf)) > 0) os.write(buf, 0, n);
                os.close(); os = null;
                v.clear(); v.put(MediaStore.MediaColumns.IS_PENDING, 0);
                act.getContentResolver().update(uri, v, null, null);
            } else {
                File dir = act.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS);
                if (dir == null) dir = act.getFilesDir();
                if (!dir.exists()) dir.mkdirs();
                os = new FileOutputStream(new File(dir, name));
                byte[] buf = new byte[65536]; int n;
                while ((n = in.read(buf)) > 0) os.write(buf, 0, n);
            }
        } finally {
            try { in.close(); } catch (Throwable t) { }
            try { if (os != null) os.close(); } catch (Throwable t) { }
        }
    }

    private void shareFile(final File f, final String mime, final String name) {
        act.runOnUiThread(new Runnable() {
            @Override public void run() {
                try {
                    Uri u = androidx.core.content.FileProvider.getUriForFile(act, act.getPackageName() + ".fileprovider", f);
                    Intent i = new Intent(Intent.ACTION_SEND);
                    i.setType(mime);
                    i.putExtra(Intent.EXTRA_STREAM, u);
                    i.putExtra(Intent.EXTRA_SUBJECT, name);
                    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    act.startActivity(Intent.createChooser(i, name));
                } catch (Throwable t) { }
            }
        });
    }

    @JavascriptInterface
    public boolean saveBegin(String name, String mime) {
        try {
            if (saveOut != null) { try { saveOut.close(); } catch (Throwable t) { } }
            saveName = clean(name, "My Money file");
            saveMime = (mime == null || mime.isEmpty()) ? "application/octet-stream" : mime;
            saveFile = new File(cacheDir(), saveName);
            saveOut = new FileOutputStream(saveFile);
            return true;
        } catch (Throwable t) { saveOut = null; return false; }
    }

    @JavascriptInterface
    public boolean saveChunk(String b64) {
        try { saveOut.write(Base64.decode(b64, Base64.DEFAULT)); return true; } catch (Throwable t) { return false; }
    }

    @JavascriptInterface
    public void saveEnd(final boolean share) {
        final File f = saveFile; final String name = saveName, mime = saveMime;
        try { saveOut.close(); } catch (Throwable t) { }
        saveOut = null;
        new Thread(new Runnable() {
            @Override public void run() {
                try {
                    copyToDownloads(f, name, mime);
                    cb("save", true, name, share, "");
                    if (share) shareFile(f, mime, name);
                } catch (Throwable t) { cb("save", false, name, false, String.valueOf(t)); }
            }
        }).start();
    }

    /* ---------- real PDF: Chromium's own print engine writes the file (vector text, real page breaks, tiny memory) ---------- */
    @JavascriptInterface
    public void pdf(final String docsJson, final String title, final boolean share) {
        act.runOnUiThread(new Runnable() {
            @Override public void run() {
                try {
                    JSONArray a = new JSONArray(docsJson);
                    new PdfJob(a.getString(0), clean(title, "My money"), share).start();
                } catch (Throwable t) { cb("pdf", false, "", false, String.valueOf(t)); }
            }
        });
    }

    private class PdfJob {
        final String html, name; final boolean share;
        boolean done = false; WebView wv; int tries = 0;
        final android.os.Handler hd = new android.os.Handler(android.os.Looper.getMainLooper());

        PdfJob(String html, String name, boolean share) { this.html = html; this.name = name; this.share = share; }

        void start() {
            final ViewGroup root = (ViewGroup) act.getWindow().getDecorView();
            final float d = act.getResources().getDisplayMetrics().density;
            final int w = Math.round(794 * d), h = Math.round(1123 * d);
            wv = new WebView(act);
            WebSettings s = wv.getSettings();
            s.setJavaScriptEnabled(true);
            s.setAllowFileAccess(false);
            wv.setAlpha(0.01f);
            wv.setEnabled(false);
            /* behind the app (index 0): it never takes a touch and the person never sees it */
            root.addView(wv, 0, new FrameLayout.LayoutParams(w, h, Gravity.TOP | Gravity.START));
            hd.postDelayed(new Runnable() { @Override public void run() { if (!done) fail("timeout"); } }, 90000);
            wv.setWebViewClient(new WebViewClient() {
                @Override public void onPageFinished(WebView view, String url) { waitFonts(); }
            });
            wv.loadDataWithBaseURL("https://localhost/", html, "text/html", "UTF-8", null);
        }

        /* wait (up to ~4 s) until the embedded fonts are decoded, then let the page's fit script run once more */
        void waitFonts() {
            if (done) return;
            try {
                wv.evaluateJavascript("(document.fonts&&document.fonts.status)||'x'", new android.webkit.ValueCallback<String>() {
                    @Override public void onReceiveValue(String v) {
                        if (done) return;
                        boolean ok = v != null && (v.contains("loaded") || v.contains("\"x\""));
                        if (!ok && ++tries < 14) hd.postDelayed(new Runnable() { @Override public void run() { waitFonts(); } }, 300);
                        else hd.postDelayed(new Runnable() { @Override public void run() { export(); } }, 500);
                    }
                });
            } catch (Throwable t) { fail(t); }
        }

        void export() {
            if (done) return;
            try {
                final File f = new File(cacheDir(), name + ".pdf");
                if (f.exists()) f.delete();
                PrintDocumentAdapter ad = wv.createPrintDocumentAdapter(name);
                android.print.PdfExporter.export(ad, f, new android.print.PdfExporter.Done() {
                    @Override public void ok() { finish(f); }
                    @Override public void fail(String e) { PdfJob.this.fail(e); }
                });
            } catch (Throwable t) { fail(t); }
        }

        void fail(Object t) {
            if (done) return; done = true;
            cleanup();
            cb("pdf", false, "", false, String.valueOf(t));
        }

        void cleanup() {
            try { ViewGroup p = (ViewGroup) wv.getParent(); if (p != null) p.removeView(wv); wv.destroy(); } catch (Throwable t) { }
        }

        void finish(final File f) {
            if (done) return; done = true;
            cleanup();
            new Thread(new Runnable() {
                @Override public void run() {
                    try {
                        if (f.length() < 200) throw new Exception("empty pdf");
                        copyToDownloads(f, name + ".pdf", "application/pdf");
                        cb("pdf", true, name + ".pdf", share, "");
                        if (share) shareFile(f, "application/pdf", name + ".pdf");
                    } catch (Throwable t) { cb("pdf", false, name + ".pdf", false, String.valueOf(t)); }
                }
            }).start();
        }
    }
}
