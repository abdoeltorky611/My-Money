package com.abdo.mymoney;

import android.os.Bundle;
import android.webkit.ValueCallback;
import android.webkit.WebView;
import androidx.activity.OnBackPressedCallback;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        try { getBridge().getWebView().addJavascriptInterface(new PrintBridge(this, getBridge().getWebView()), "AndroidPrint"); } catch (Throwable t) { }
        /* back gesture / button: the page closes whatever is open (menu, editor, preview...). When nothing is open the app only goes to the background, so it is never killed and comes back instantly. */
        try {
            getOnBackPressedDispatcher().addCallback(this, new OnBackPressedCallback(true) {
                @Override public void handleOnBackPressed() {
                    try {
                        final WebView wv = getBridge().getWebView();
                        wv.evaluateJavascript("(function(){try{return window.__mmBack&&window.__mmBack()?'1':'0'}catch(e){return '0'}})()", new ValueCallback<String>() {
                            @Override public void onReceiveValue(String v) { if (v == null || !v.contains("1")) moveTaskToBack(true); }
                        });
                    } catch (Throwable t) { moveTaskToBack(true); }
                }
            });
        } catch (Throwable t) { }
    }
}
