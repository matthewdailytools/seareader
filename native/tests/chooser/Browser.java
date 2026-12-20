package test.seareader.browser;

import android.app.Activity;
import android.net.Uri;
import android.os.Bundle;
import android.webkit.WebResourceRequest;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.LinearLayout;
import android.widget.TextView;

// Disposable emulator only. Show the committed origin without exposing authorization parameters.
public final class Browser extends Activity {
    private static boolean allowed(Uri uri) {
        return uri != null && "https".equals(uri.getScheme())
            && ("seareader-staging.onlinefreetools.org".equals(uri.getEncodedAuthority())
                || "perceptive-pine-45-staging.authkit.app".equals(uri.getEncodedAuthority())
                || "api.workos.com".equals(uri.getEncodedAuthority()));
    }

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        Uri target = getIntent().getData();
        if (!allowed(target)) {
            finish();
            return;
        }
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setFitsSystemWindows(true);
        TextView origin = new TextView(this);
        origin.setId(R.id.origin);
        layout.addView(origin);
        WebView page = new WebView(this);
        layout.addView(page, new LinearLayout.LayoutParams(-1, 0, 1));
        setContentView(layout);
        page.getSettings().setAllowFileAccess(false);
        page.getSettings().setAllowContentAccess(false);
        page.getSettings().setJavaScriptEnabled(true);
        page.getSettings().setDomStorageEnabled(true);
        page.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return request.isForMainFrame() && !allowed(request.getUrl());
            }
            @Override public void onPageCommitVisible(WebView view, String url) {
                Uri uri = Uri.parse(url);
                origin.setText(allowed(uri) ? "https://" + uri.getHost() : "");
            }
        });
        page.loadUrl(target.toString());
    }
}
