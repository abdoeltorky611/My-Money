package com.abdo.mymoney;

import android.os.Bundle;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        try { getBridge().getWebView().addJavascriptInterface(new PrintBridge(this, getBridge().getWebView()), "AndroidPrint"); } catch (Throwable t) { }
    }
}
