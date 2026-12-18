package com.unified.authcenter;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import android.net.Uri;
import android.net.http.SslCertificate;
import android.net.http.SslError;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.webkit.CookieManager;
import android.webkit.JsPromptResult;
import android.webkit.JsResult;
import android.webkit.SslErrorHandler;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ProgressBar;
import android.widget.Toast;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.security.MessageDigest;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;

/**
 * 统一账号中心极简 WebView 壳：加载远端 /auth/，仅信任内置服务器证书。
 * 深链：authcenter://authorize?... ；回跳：quizbook://auth/callback?...
 */
public class MainActivity extends Activity {

    private static final String DEFAULT_SERVER = "https://auth.example.com/auth/";
    private static final String AUTH_BASE = "https://auth.example.com/auth/authorize";
    private static final String QUIZBOOK_PACKAGE = "com.quizbook.local";

    private WebView web;
    private ProgressBar progress;
    private String baseUrl;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        applyChrome();

        baseUrl = readAsset("server.txt").trim();
        if (baseUrl.isEmpty()) baseUrl = DEFAULT_SERVER;

        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(0xFF0B1118);

        web = new WebView(this);
        web.setBackgroundColor(0xFF0B1118);
        root.addView(web, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        progress = new ProgressBar(this);
        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.gravity = Gravity.CENTER;
        root.addView(progress, lp);
        setContentView(root);

        WebView.setWebContentsDebuggingEnabled(true);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setDatabaseEnabled(true);
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        s.setSupportZoom(false);
        s.setBuiltInZoomControls(false);
        s.setTextZoom(100);
        s.setCacheMode(WebSettings.LOAD_DEFAULT);
        if (Build.VERSION.SDK_INT >= 21) {
            s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        }
        if (Build.VERSION.SDK_INT >= 29) {
            s.setForceDark(WebSettings.FORCE_DARK_OFF);
        }

        CookieManager cm = CookieManager.getInstance();
        cm.setAcceptCookie(true);
        if (Build.VERSION.SDK_INT >= 21) cm.setAcceptThirdPartyCookies(web, true);

        web.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                Uri uri = request == null ? null : request.getUrl();
                return handleUri(uri);
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView view, String url) {
                Uri uri = url == null ? null : Uri.parse(url);
                return handleUri(uri);
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                if (progress != null) progress.setVisibility(View.GONE);
                CookieManager.getInstance().flush();
            }

            @Override
            public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
                if (request != null && request.isForMainFrame() && progress != null) {
                    progress.setVisibility(View.GONE);
                }
            }

            @Override
            public void onReceivedSslError(WebView view, SslErrorHandler handler, SslError error) {
                if (error != null && isPinned(error.getCertificate())) {
                    handler.proceed();
                } else {
                    handler.cancel();
                }
            }
        });

        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onJsAlert(WebView view, String url, String message, final JsResult result) {
                new AlertDialog.Builder(MainActivity.this)
                        .setTitle("提示")
                        .setMessage(message)
                        .setPositiveButton("知道了", new DialogInterface.OnClickListener() {
                            @Override public void onClick(DialogInterface dialog, int which) { result.confirm(); }
                        })
                        .setOnCancelListener(new DialogInterface.OnCancelListener() {
                            @Override public void onCancel(DialogInterface dialog) { result.cancel(); }
                        })
                        .show();
                return true;
            }

            @Override
            public boolean onJsConfirm(WebView view, String url, String message, final JsResult result) {
                new AlertDialog.Builder(MainActivity.this)
                        .setTitle("请确认")
                        .setMessage(message)
                        .setPositiveButton("确定", new DialogInterface.OnClickListener() {
                            @Override public void onClick(DialogInterface dialog, int which) { result.confirm(); }
                        })
                        .setNegativeButton("取消", new DialogInterface.OnClickListener() {
                            @Override public void onClick(DialogInterface dialog, int which) { result.cancel(); }
                        })
                        .setOnCancelListener(new DialogInterface.OnCancelListener() {
                            @Override public void onCancel(DialogInterface dialog) { result.cancel(); }
                        })
                        .show();
                return true;
            }

            @Override
            public boolean onJsPrompt(WebView view, String url, String message, String defaultValue,
                                      final JsPromptResult result) {
                final EditText input = new EditText(MainActivity.this);
                input.setSingleLine(true);
                input.setText(defaultValue == null ? "" : defaultValue);
                input.setSelection(input.getText().length());
                new AlertDialog.Builder(MainActivity.this)
                        .setTitle("请输入")
                        .setMessage(message)
                        .setView(input)
                        .setPositiveButton("确定", new DialogInterface.OnClickListener() {
                            @Override public void onClick(DialogInterface dialog, int which) {
                                result.confirm(input.getText().toString());
                            }
                        })
                        .setNegativeButton("取消", new DialogInterface.OnClickListener() {
                            @Override public void onClick(DialogInterface dialog, int which) { result.cancel(); }
                        })
                        .setOnCancelListener(new DialogInterface.OnCancelListener() {
                            @Override public void onCancel(DialogInterface dialog) { result.cancel(); }
                        })
                        .show();
                return true;
            }
        });

        handleIntent(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        handleIntent(intent);
    }

    private void handleIntent(Intent intent) {
        String authorizeUrl = authorizeUrlFromIntent(intent);
        if (web != null) {
            web.loadUrl(authorizeUrl != null ? authorizeUrl : baseUrl);
        }
    }

    /** 深链入口：authcenter://authorize?... 拼成 https 授权地址（不带 fragment）。 */
    private String authorizeUrlFromIntent(Intent intent) {
        if (intent == null) return null;
        Uri data = intent.getData();
        return authorizeUrlFromUri(data);
    }

    private String authorizeUrlFromUri(Uri uri) {
        if (uri == null) return null;
        if (!"authcenter".equals(uri.getScheme())) return null;
        if (!"authorize".equals(uri.getHost())) return null;
        String q = uri.getEncodedQuery();
        if (q == null || q.isEmpty()) return AUTH_BASE;
        return AUTH_BASE + "?" + q;
    }

    /** WebView 内的 URL 拦截：回跳 QuizBook、内部 authcenter 深链转 https，其余放行。 */
    private boolean handleUri(Uri uri) {
        if (uri == null) return false;
        String scheme = uri.getScheme();
        if (scheme == null) return false;

        if ("quizbook".equals(scheme)) {
            Intent i = new Intent(Intent.ACTION_VIEW, uri);
            i.setPackage(QUIZBOOK_PACKAGE);
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            try {
                startActivity(i);
            } catch (Exception e) {
                Toast.makeText(this, "未安装资料与记录 App", Toast.LENGTH_LONG).show();
            }
            return true;
        }

        if ("authcenter".equals(scheme)) {
            String url = authorizeUrlFromUri(uri);
            if (url != null && web != null) web.loadUrl(url);
            return true;
        }

        if ("http".equals(scheme) || "https".equals(scheme)) {
            return false;
        }

        // 其他外部 scheme：交给系统；无法处理则忽略。
        try {
            Intent i = new Intent(Intent.ACTION_VIEW, uri);
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            startActivity(i);
        } catch (Exception ignored) {
        }
        return true;
    }

    private void applyChrome() {
        Window w = getWindow();
        w.setStatusBarColor(0xFF0B1118);
        w.setNavigationBarColor(0xFF0E161F);
        int flags = 0;
        if (Build.VERSION.SDK_INT >= 23) flags &= ~View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
        if (Build.VERSION.SDK_INT >= 26) flags &= ~View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
        w.getDecorView().setSystemUiVisibility(flags);
    }

    private String readAsset(String name) {
        try (InputStream in = getAssets().open(name)) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buf = new byte[4096];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
            return out.toString("UTF-8");
        } catch (Exception e) {
            return "";
        }
    }

    private boolean isPinned(SslCertificate sslCert) {
        if (sslCert == null) return false;
        try {
            X509Certificate served = sslCert.getX509Certificate();
            if (served == null) return false;
            X509Certificate pinned;
            try (InputStream in = getAssets().open("server-cert.cer")) {
                pinned = (X509Certificate) CertificateFactory.getInstance("X.509").generateCertificate(in);
            }
            MessageDigest md = MessageDigest.getInstance("SHA-256");
            byte[] a = md.digest(served.getEncoded());
            byte[] b = md.digest(pinned.getEncoded());
            return MessageDigest.isEqual(a, b);
        } catch (Exception e) {
            return false;
        }
    }

    @Override
    public void onBackPressed() {
        if (web != null && web.canGoBack()) {
            web.goBack();
        } else {
            super.onBackPressed();
        }
    }

    @Override
    protected void onPause() {
        super.onPause();
        if (web != null) {
            CookieManager.getInstance().flush();
            web.onPause();
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (web != null) web.onResume();
    }

    @Override
    protected void onDestroy() {
        if (web != null) {
            web.destroy();
            web = null;
        }
        super.onDestroy();
    }

    @Override
    public void onConfigurationChanged(android.content.res.Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
    }
}
