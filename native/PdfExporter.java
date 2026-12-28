package android.print;

import android.os.Bundle;
import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;

import java.io.File;

/**
 * Lives in android.print because LayoutResultCallback / WriteResultCallback can only be created from that package.
 * Runs a WebView's print adapter straight into a file: no print screen, no bitmap drawing.
 */
public class PdfExporter {
    public interface Done { void ok(); void fail(String why); }

    public static void export(final PrintDocumentAdapter ad, final File out, final Done done) {
        final PrintAttributes attrs = new PrintAttributes.Builder()
                .setMediaSize(PrintAttributes.MediaSize.ISO_A4)
                .setResolution(new PrintAttributes.Resolution("pdf", "pdf", 300, 300))
                .setMinMargins(PrintAttributes.Margins.NO_MARGINS)
                .build();
        try {
            ad.onStart();
            ad.onLayout(null, attrs, new CancellationSignal(), new PrintDocumentAdapter.LayoutResultCallback() {
                @Override public void onLayoutFinished(PrintDocumentInfo info, boolean changed) {
                    try {
                        final ParcelFileDescriptor pfd = ParcelFileDescriptor.open(out,
                                ParcelFileDescriptor.MODE_READ_WRITE | ParcelFileDescriptor.MODE_CREATE | ParcelFileDescriptor.MODE_TRUNCATE);
                        ad.onWrite(new PageRange[]{PageRange.ALL_PAGES}, pfd, new CancellationSignal(), new PrintDocumentAdapter.WriteResultCallback() {
                            @Override public void onWriteFinished(PageRange[] pages) {
                                try { pfd.close(); } catch (Throwable t) { }
                                try { ad.onFinish(); } catch (Throwable t) { }
                                done.ok();
                            }
                            @Override public void onWriteFailed(CharSequence error) {
                                try { pfd.close(); } catch (Throwable t) { }
                                done.fail("write: " + error);
                            }
                            @Override public void onWriteCancelled() {
                                try { pfd.close(); } catch (Throwable t) { }
                                done.fail("write cancelled");
                            }
                        });
                    } catch (Throwable t) { done.fail(String.valueOf(t)); }
                }
                @Override public void onLayoutFailed(CharSequence error) { done.fail("layout: " + error); }
                @Override public void onLayoutCancelled() { done.fail("layout cancelled"); }
            }, new Bundle());
        } catch (Throwable t) { done.fail(String.valueOf(t)); }
    }
}
