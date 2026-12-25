package com.quizbook.local;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ContentValues;
import android.content.ContentResolver;
import android.content.ComponentName;
import android.content.Context;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.provider.OpenableColumns;
import android.provider.Settings;
import android.provider.MediaStore;
import android.util.Base64;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.JavascriptInterface;
import android.webkit.JsPromptResult;
import android.webkit.JsResult;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.RandomAccessFile;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.Date;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

import javax.net.ssl.HttpsURLConnection;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocketFactory;
import javax.net.ssl.TrustManagerFactory;

public class MainActivity extends Activity {

    private static final String TAG = "QuizBook";
    private static final String HOST = "https://app.local/";
    private static final String PREFS = "quizbook";
    private static final String KEY_SERVER = "server";
    private static final int REQ_FILE = 1001;
    private static final long MAX_SHARE_BYTES = 200L * 1024 * 1024;

    private WebView web;
    private Updater updater;
    private View mask;
    private ValueCallback<Uri[]> fileCallback;
    private String pendingAuthCallback;
    private boolean pageReady = false;
    private LanServer lanServer;
    private LanDiscovery lanDiscovery;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final List<SharedItem> sharedItems = new ArrayList<>();
    // 运行日志：保留 30 天，单日文件 1 MB，超了只留最新 512 KB
    private static final int LOG_KEEP_DAYS = 30;
    private static final long LOG_DAY_MAX = 1024L * 1024;
    private static final long LOG_DAY_KEEP = 512L * 1024;
    private long lastLogPrune = 0;

    private static final class SharedItem {
        String token;
        String name;
        String mime;
        long size;
        File file;
        String text;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (Build.VERSION.SDK_INT >= 21) {
            applyChrome(false);
        }
        buildUi();
        loadApp();
        cleanupSharedCache();
        handleIntent(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        handleIntent(intent);
    }

    /** 默认浅色；网页切深色时同步系统栏，避免白底配黑状态栏。 */
    private void applyChrome(boolean dark) {
        if (Build.VERSION.SDK_INT < 21) return;
        getWindow().setStatusBarColor(Color.parseColor(dark ? "#0B1118" : "#F3F6FA"));
        getWindow().setNavigationBarColor(Color.parseColor(dark ? "#0E161F" : "#FFFFFF"));
        int flags = 0;
        if (!dark && Build.VERSION.SDK_INT >= 23) flags |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
        if (!dark && Build.VERSION.SDK_INT >= 26) flags |= View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
        getWindow().getDecorView().setSystemUiVisibility(flags);
    }

    private void buildUi() {
        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.parseColor("#0B1118"));

        web = new WebView(this);
        web.setBackgroundColor(Color.parseColor("#0B1118"));
        root.addView(web, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER);
        ProgressBar bar = new ProgressBar(this);
        box.addView(bar);
        TextView tv = new TextView(this);
        tv.setText("资料与记录");
        tv.setTextSize(15);
        tv.setTextColor(Color.parseColor("#8D9EB0"));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(14);
        box.addView(tv, lp);

        mask = box;
        root.addView(mask, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        setContentView(root);

        ui.postDelayed(new Runnable() {
            @Override public void run() { hideMask(); }
        }, 12000);
    }

    private int dp(int v) {
        return (int) (v * getResources().getDisplayMetrics().density + 0.5f);
    }

    private void hideMask() {
        if (mask != null && mask.getVisibility() == View.VISIBLE) {
            mask.setVisibility(View.GONE);
        }
    }

    @SuppressWarnings("SetJavaScriptEnabled")
    private void loadApp() {
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setDatabaseEnabled(true);
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(true);
        s.setSupportZoom(false);
        s.setBuiltInZoomControls(false);
        s.setTextZoom(100);
        s.setCacheMode(WebSettings.LOAD_DEFAULT);
        if (Build.VERSION.SDK_INT >= 21) {
            s.setMixedContentMode(WebSettings.MIXED_CONTENT_ALWAYS_ALLOW);
        }
        if (Build.VERSION.SDK_INT >= 29) {
            s.setForceDark(WebSettings.FORCE_DARK_OFF);
        }

        web.addJavascriptInterface(new Bridge(), "Native");
        updater = new Updater(this, web);
        web.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest req) {
                Uri u = req.getUrl();
                if (u == null || !"app.local".equals(u.getHost())) return null;
                String path = u.getPath();
                if (path == null || path.isEmpty() || "/".equals(path)) path = "/index.html";
                if (path.startsWith("/shared/")) {
                    SharedItem item = findShared(path.substring("/shared/".length()));
                    if (item != null && item.file != null && item.file.exists()) {
                        try {
                            FileInputStream fis = new FileInputStream(item.file);
                            Map<String, String> headers = new HashMap<>();
                            headers.put("Content-Type", item.mime);
                            headers.put("Content-Length", String.valueOf(item.file.length()));
                            headers.put("Cache-Control", "no-store");
                            return new WebResourceResponse(item.mime, null, 200, "OK", headers, fis);
                        } catch (Exception e) {
                            Log.w(TAG, "shared miss " + path);
                        }
                    }
                    return new WebResourceResponse("text/plain", "utf-8", 404, "Not Found",
                            new HashMap<String, String>(), new ByteArrayInputStream("not found".getBytes()));
                }
                try {
                    InputStream in = getAssets().open(path.substring(1));
                    Map<String, String> headers = new HashMap<>();
                    headers.put("Cache-Control", "no-store");
                    String mime = mimeOf(path);
                    return new WebResourceResponse(mime, isText(mime) ? "utf-8" : null, 200, "OK", headers, in);
                } catch (Exception e) {
                    Log.w(TAG, "asset miss " + path);
                    return new WebResourceResponse("text/plain", "utf-8", 404, "Not Found",
                            new HashMap<String, String>(), new ByteArrayInputStream("not found".getBytes()));
                }
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                hideMask();
                pageReady = true;
                flushPendingAuthCallback();
            }

            @Override
            public boolean onRenderProcessGone(WebView view, android.webkit.RenderProcessGoneDetail detail) {
                Log.e(TAG, "render process gone");
                ui.post(new Runnable() {
                    @Override public void run() {
                        Toast.makeText(MainActivity.this, "界面进程重启", Toast.LENGTH_SHORT).show();
                        recreate();
                    }
                });
                return true;
            }
        });

        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onConsoleMessage(android.webkit.ConsoleMessage cm) {
                Log.e(TAG, "console " + cm.message() + " @" + cm.lineNumber());
                return true;
            }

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
            public boolean onJsPrompt(WebView view, String url, String message, String defaultValue, final JsPromptResult result) {
                final EditText input = new EditText(MainActivity.this);
                input.setSingleLine(true);
                input.setText(defaultValue == null ? "" : defaultValue);
                input.setSelection(input.getText().length());
                new AlertDialog.Builder(MainActivity.this)
                        .setTitle("请输入")
                        .setMessage(message)
                        .setView(input)
                        .setPositiveButton("确定", new DialogInterface.OnClickListener() {
                            @Override public void onClick(DialogInterface dialog, int which) { result.confirm(input.getText().toString()); }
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
            public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback,
                                             FileChooserParams params) {
                if (fileCallback != null) {
                    fileCallback.onReceiveValue(null);
                }
                fileCallback = callback;
                try {
                    Intent i = new Intent(Intent.ACTION_GET_CONTENT);
                    i.addCategory(Intent.CATEGORY_OPENABLE);
                    i.setType("*/*");
                    i.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{
                            "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                            "application/msword",
                            "application/pdf",
                            "image/*",
                            "text/plain"
                    });
                    startActivityForResult(Intent.createChooser(i, "选择题库文件"), REQ_FILE);
                    return true;
                } catch (Exception e) {
                    fileCallback = null;
                    Toast.makeText(MainActivity.this, "没有可用的文件选择器", Toast.LENGTH_SHORT).show();
                    return false;
                }
            }
        });

        web.loadUrl(HOST + "index.html");
    }

    private String mimeOf(String path) {
        String p = path.toLowerCase();
        if (p.endsWith(".html")) return "text/html";
        if (p.endsWith(".js")) return "application/javascript";
        if (p.endsWith(".css")) return "text/css";
        if (p.endsWith(".png")) return "image/png";
        if (p.endsWith(".jpg") || p.endsWith(".jpeg")) return "image/jpeg";
        if (p.endsWith(".svg")) return "image/svg+xml";
        if (p.endsWith(".json")) return "application/json";
        if (p.endsWith(".webmanifest")) return "application/manifest+json";
        return "application/octet-stream";
    }

    private boolean isText(String mime) {
        return mime.startsWith("text/") || mime.contains("javascript") || mime.contains("json");
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        if (requestCode == REQ_FILE) {
            Uri[] result = null;
            if (resultCode == RESULT_OK && data != null && data.getData() != null) {
                result = new Uri[]{data.getData()};
            }
            if (fileCallback != null) {
                fileCallback.onReceiveValue(result);
                fileCallback = null;
            }
            return;
        }
        super.onActivityResult(requestCode, resultCode, data);
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (updater != null) updater.clearNotice();
        if (web != null) {
            web.post(new Runnable() {
                @Override public void run() {
                    web.evaluateJavascript("window.__qbResume && window.__qbResume()", null);
                }
            });
        }
    }

    @Override
    public void onBackPressed() {
        final WebView w = web;
        if (w == null) {
            systemBack();
            return;
        }
        // 先问网页：有弹层（编辑页 / 选择器 / 查看器）就先关掉它，别一按返回就把 App 退出去
        w.evaluateJavascript("window.__qbBack ? (window.__qbBack() ? '1' : '0') : '0'",
                new android.webkit.ValueCallback<String>() {
                    @Override
                    public void onReceiveValue(String value) {
                        if (value != null && value.indexOf('1') >= 0) return;
                        if (w.canGoBack()) {
                            w.goBack();
                        } else {
                            systemBack();
                        }
                    }
                });
    }

    private void systemBack() {
        super.onBackPressed();
    }

    @Override
    protected void onDestroy() {
        if (lanDiscovery != null) {
            lanDiscovery.stop();
            lanDiscovery = null;
        }
        if (lanServer != null) {
            lanServer.stop();
            lanServer = null;
        }
        if (web != null) {
            web.removeJavascriptInterface("Native");
            web.destroy();
            web = null;
        }
        super.onDestroy();
    }

    // ── 接收其他应用分享 / 打开的文件 ───────────────────────
    private void cleanupSharedCache() {
        try {
            File dir = new File(getCacheDir(), "shared");
            File[] files = dir.listFiles();
            if (files != null) {
                for (File f : files) f.delete();
            }
        } catch (Exception e) {
            Log.w(TAG, "cleanup shared failed");
        }
    }

    private void handleIntent(final Intent intent) {
        if (intent == null) return;
        String action = intent.getAction();
        if (action == null) return;

        // 统一登录回跳深链：quizbook://auth/callback?... 优先交给登录桥接，不当成分享文件导入。
        if (Intent.ACTION_VIEW.equals(action) && intent.getData() != null) {
            Uri d = intent.getData();
            if ("quizbook".equals(d.getScheme()) && "auth".equals(d.getHost())) {
                String p = d.getPath();
                if (p != null && p.startsWith("/callback")) {
                    deliverAuthCallback(d.toString());
                    return;
                }
            }
        }
        if (!Intent.ACTION_SEND.equals(action)
                && !Intent.ACTION_SEND_MULTIPLE.equals(action)
                && !Intent.ACTION_VIEW.equals(action)) {
            return;
        }

        final String type = intent.getType();
        String text = Intent.ACTION_VIEW.equals(action) ? null : intent.getStringExtra(Intent.EXTRA_TEXT);
        final List<Uri> uris = new ArrayList<>();
        if (Intent.ACTION_VIEW.equals(action)) {
            Uri data = intent.getData();
            if (data != null) uris.add(data);
        } else if (Intent.ACTION_SEND.equals(action)) {
            Uri stream = streamOf(intent);
            if (stream != null) uris.add(stream);
        } else {
            ArrayList<Uri> streams = streamsOf(intent);
            if (streams != null) uris.addAll(streams);
        }
        if ((text == null || text.trim().isEmpty()) && uris.isEmpty()) return;

        final String sharedText = text == null ? null
                : (text.length() > 200000 ? text.substring(0, 200000) : text);

        new Thread(new Runnable() {
            @Override public void run() {
                int added = 0;
                int failed = 0;
                if (sharedText != null && !sharedText.trim().isEmpty()) {
                    addSharedText(sharedText);
                    added++;
                }
                for (Uri uri : uris) {
                    if (importSharedUri(uri, type)) added++; else failed++;
                }
                final int ok = added;
                final int bad = failed;
                ui.post(new Runnable() {
                    @Override public void run() {
                        if (ok > 0) {
                            notifyShared();
                            Toast.makeText(MainActivity.this, "收到 " + ok + " 个分享内容", Toast.LENGTH_SHORT).show();
                        } else if (bad > 0) {
                            Toast.makeText(MainActivity.this, "分享内容不支持，或超过 " + (MAX_SHARE_BYTES / (1024 * 1024)) + "MB", Toast.LENGTH_LONG).show();
                        }
                    }
                });
            }
        }).start();
    }

    /** 统一登录回跳：保存回调 URL，页面就绪后注入前端；未就绪则等 onPageFinished 中补发。 */
    private void deliverAuthCallback(String url) {
        pendingAuthCallback = url;
        if (web != null && pageReady) flushPendingAuthCallback();
    }

    private void flushPendingAuthCallback() {
        if (pendingAuthCallback == null || web == null) return;
        final String url = pendingAuthCallback;
        pendingAuthCallback = null;
        try {
            String js = "window.__qbUnifiedAuthCallback && window.__qbUnifiedAuthCallback("
                    + JSONObject.quote(url) + ")";
            web.evaluateJavascript(js, null);
        } catch (Exception e) {
            Log.w(TAG, "auth callback inject failed: " + e.getMessage());
        }
    }

    @SuppressWarnings("deprecation")
    private Uri streamOf(Intent intent) {
        Object o = intent.getParcelableExtra(Intent.EXTRA_STREAM);
        return o instanceof Uri ? (Uri) o : null;
    }

    @SuppressWarnings("deprecation")
    private ArrayList<Uri> streamsOf(Intent intent) {
        return intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM);
    }

    private boolean addSharedText(String text) {
        SharedItem it = new SharedItem();
        it.token = "t" + System.currentTimeMillis() + "_" + (sharedItems.size() + 1);
        it.name = "分享文本";
        it.mime = "text/plain";
        it.text = text;
        it.size = text.getBytes().length;
        synchronized (sharedItems) {
            sharedItems.add(it);
        }
        return true;
    }

    private boolean importSharedUri(Uri uri, String type) {
        ContentResolver resolver = getContentResolver();
        String name = null;
        long size = -1;
        try (Cursor c = resolver.query(uri,
                new String[]{OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE}, null, null, null)) {
            if (c != null && c.moveToFirst()) {
                int ni = c.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                int si = c.getColumnIndex(OpenableColumns.SIZE);
                if (ni >= 0) name = c.getString(ni);
                if (si >= 0 && !c.isNull(si)) size = c.getLong(si);
            }
        } catch (Exception e) {
            Log.w(TAG, "query shared failed");
        }
        if (name == null || name.trim().isEmpty()) {
            String last = uri.getLastPathSegment();
            name = last == null ? "分享文件" : last;
        }
        name = safeName(name);

        String mime = type;
        if (mime == null || mime.isEmpty() || "*/*".equals(mime)) {
            try { mime = resolver.getType(uri); } catch (Exception e) {}
        }
        String ext = extOf(name);
        if (ext.isEmpty()) ext = extForMime(mime);
        if (!isAllowedExt(ext)) {
            Log.w(TAG, "shared type not supported: " + name + " " + mime);
            return false;
        }
        if (extOf(name).isEmpty()) name = name + ext;
        if (mime == null || mime.isEmpty()) mime = mimeForName(name);
        if (size > MAX_SHARE_BYTES) {
            Log.w(TAG, "shared file too large: " + size);
            return false;
        }

        File dir = new File(getCacheDir(), "shared");
        if (!dir.exists() && !dir.mkdirs()) return false;
        String token = "s" + System.currentTimeMillis() + "_" + (sharedItems.size() + 1);
        File out = new File(dir, token + ext);
        long total = 0;
        InputStream in = null;
        FileOutputStream fos = null;
        try {
            in = resolver.openInputStream(uri);
            if (in == null) return false;
            fos = new FileOutputStream(out);
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0) {
                total += n;
                if (total > MAX_SHARE_BYTES) throw new RuntimeException("too large");
                fos.write(buf, 0, n);
            }
            fos.close();
            fos = null;
        } catch (Exception e) {
            Log.w(TAG, "copy shared failed: " + e.getMessage());
            out.delete();
            return false;
        } finally {
            try { if (in != null) in.close(); } catch (Exception e) {}
            try { if (fos != null) fos.close(); } catch (Exception e) {}
        }
        if (total < 1) {
            out.delete();
            return false;
        }

        SharedItem it = new SharedItem();
        it.token = token;
        it.name = name;
        it.mime = mime;
        it.size = total;
        it.file = out;
        synchronized (sharedItems) {
            sharedItems.add(it);
        }
        return true;
    }

    private String extOf(String name) {
        if (name == null) return "";
        int slash = Math.max(name.lastIndexOf('/'), name.lastIndexOf('\\'));
        int dot = name.lastIndexOf('.');
        if (dot < 0 || dot <= slash) return "";
        String e = name.substring(dot).toLowerCase();
        return e.length() <= 10 ? e : "";
    }

    private String extForMime(String mime) {
        if (mime == null) return "";
        String m = mime.toLowerCase();
        if (m.equals("application/pdf")) return ".pdf";
        if (m.equals("application/msword")) return ".doc";
        if (m.contains("wordprocessingml.document")) return ".docx";
        if (m.startsWith("image/png")) return ".png";
        if (m.startsWith("image/jpeg")) return ".jpg";
        if (m.startsWith("image/webp")) return ".webp";
        if (m.startsWith("image/gif")) return ".gif";
        if (m.startsWith("text/markdown")) return ".md";
        if (m.startsWith("text/plain")) return ".txt";
        return "";
    }

    private boolean isAllowedExt(String ext) {
        return ".pdf".equals(ext) || ".doc".equals(ext) || ".docx".equals(ext)
                || ".png".equals(ext) || ".jpg".equals(ext) || ".jpeg".equals(ext)
                || ".webp".equals(ext) || ".gif".equals(ext)
                || ".txt".equals(ext) || ".md".equals(ext);
    }

    private SharedItem findShared(String token) {
        synchronized (sharedItems) {
            for (SharedItem it : sharedItems) {
                if (it.token.equals(token)) return it;
            }
        }
        return null;
    }

    private String sharedInfoJson() {
        JSONArray arr = new JSONArray();
        synchronized (sharedItems) {
            for (SharedItem it : sharedItems) {
                try {
                    JSONObject o = new JSONObject();
                    o.put("token", it.token);
                    o.put("name", it.name);
                    o.put("mime", it.mime);
                    o.put("size", it.size);
                    if (it.text != null) o.put("text", it.text);
                    arr.put(o);
                } catch (Exception e) {}
            }
        }
        return arr.toString();
    }

    private void notifyShared() {
        final WebView w = web;
        if (w == null) return;
        w.post(new Runnable() {
            @Override public void run() {
                w.evaluateJavascript("window.__qbSharedChanged && window.__qbSharedChanged()", null);
            }
        });
    }

    // ── 与网页的桥 ──────────────────────────────────────────
    private class Bridge {

        /** 是否已安装「统一账号」独立 App。 */
        @JavascriptInterface
        public String hasAuthCenterApp() {
            JSONObject o = new JSONObject();
            try {
                boolean installed;
                try {
                    getPackageManager().getPackageInfo("com.unified.authcenter", 0);
                    installed = true;
                } catch (PackageManager.NameNotFoundException e) {
                    installed = false;
                }
                o.put("ok", true);
                o.put("installed", installed);
            } catch (Exception e) {
                try {
                    o.put("ok", false);
                    o.put("error", e.getClass().getSimpleName() + ": " + e.getMessage());
                } catch (Exception ignored) {
                }
            }
            return o.toString();
        }

        /** 打开统一登录：优先独立 App，未安装或启动失败则回退系统浏览器。 */
        @JavascriptInterface
        public String startUnifiedAuth(String appUrl, String browserUrl) {
            JSONObject o = new JSONObject();
            boolean appInstalled;
            try {
                getPackageManager().getPackageInfo("com.unified.authcenter", 0);
                appInstalled = true;
            } catch (Exception e) {
                appInstalled = false;
            }

            if (appInstalled && appUrl != null && !appUrl.trim().isEmpty()) {
                try {
                    Intent i = new Intent(Intent.ACTION_VIEW, Uri.parse(appUrl.trim()));
                    i.setPackage("com.unified.authcenter");
                    i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                    startActivity(i);
                    o.put("ok", true);
                    o.put("via", "app");
                    return o.toString();
                } catch (Exception e) {
                    Log.w(TAG, "start auth app failed: " + e.getMessage());
                }
            }

            if (browserUrl != null && !browserUrl.trim().isEmpty()) {
                try {
                    Intent i = new Intent(Intent.ACTION_VIEW, Uri.parse(browserUrl.trim()));
                    i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                    startActivity(i);
                    o.put("ok", true);
                    o.put("via", "browser");
                    return o.toString();
                } catch (Exception e) {
                    Log.w(TAG, "open auth browser failed: " + e.getMessage());
                    try {
                        o.put("ok", false);
                        o.put("error", e.getClass().getSimpleName() + ": " + e.getMessage());
                    } catch (Exception ignored) {
                    }
                    return o.toString();
                }
            }

            try {
                o.put("ok", false);
                o.put("error", "no url available");
            } catch (Exception ignored) {
            }
            return o.toString();
        }

        /** 统一账号服务地址：跟随当前服务器（scheme://host[:port]/auth/），供前端拼接 authorize 地址。 */
        @JavascriptInterface
        public String authBase() {
            JSONObject o = new JSONObject();
            try {
                o.put("ok", true);
                o.put("url", deriveAuthBase(server()));
            } catch (Exception ignored) {
            }
            return o.toString();
        }

        /** 从当前服务器地址推导统一账号基地址：忽略路径前缀；解析失败/为空时回退内置默认地址。 */
        private String deriveAuthBase(String raw) {
            final String fallback = "https://auth.example.com/auth/";
            if (raw == null || raw.trim().isEmpty()) return fallback;
            try {
                Uri u = Uri.parse(raw.trim());
                String scheme = u.getScheme();
                String host = u.getHost();
                if (scheme == null || host == null) return fallback;
                int port = u.getPort();
                StringBuilder sb = new StringBuilder(scheme).append("://").append(host);
                if (port != -1) sb.append(':').append(port);
                sb.append("/auth/");
                return sb.toString();
            } catch (Exception e) {
                return fallback;
            }
        }

        @JavascriptInterface
        public String lanStart(int port) {
            try {
                ensureLanServer();
                int p = lanServer.start(port <= 0 ? 8787 : port);
                if (lanDiscovery == null) lanDiscovery = new LanDiscovery();
                lanDiscovery.start(p);
                JSONObject o = new JSONObject();
                o.put("ok", true);
                o.put("port", p);
                return o.toString();
            } catch (Exception e) {
                JSONObject o = new JSONObject();
                try {
                    o.put("ok", false);
                    o.put("error", e.getClass().getSimpleName() + ": " + e.getMessage());
                } catch (Exception ignored) {}
                return o.toString();
            }
        }

        @JavascriptInterface
        public void lanStop() {
            if (lanDiscovery != null) lanDiscovery.stop();
            if (lanServer != null) lanServer.stop();
        }

        /** 让发现应答里带上账户名/设备名（改账户名后调一次即可） */
        @JavascriptInterface
        public void lanSetMeta(String json) {
            if (lanDiscovery == null) lanDiscovery = new LanDiscovery();
            lanDiscovery.setExtra(json);
        }

        /** 搜一次局域网里的 quizbook / 电脑端同步服务，返回 JSON 数组 */
        @JavascriptInterface
        public String lanScan() {
            try {
                return LanDiscovery.scan();
            } catch (Exception e) {
                return "[]";
            }
        }

        @JavascriptInterface
        public String lanInfo() {
            JSONObject o = new JSONObject();
            try {
                o.put("ok", true);
                o.put("running", lanServer != null && lanServer.isRunning());
                o.put("port", lanServer == null ? 0 : lanServer.getPort());
                o.put("ips", new JSONArray(LanServer.localIps()));
            } catch (Exception ignored) {}
            return o.toString();
        }

        @JavascriptInterface
        public void lanReply(String id, int status, String bodyBase64) {
            try {
                long key = Long.parseLong(id);
                if (lanServer != null) lanServer.reply(key, status, bodyBase64);
            } catch (Exception ignored) {}
        }

        /** 局域网同步里主动去连对方（对方可能是另一台手机，也可能是电脑上的同步服务）。 */
        private String lanFetchWithTimeout(String url, String method, String body, String key, int readTimeoutMs) {
            HttpURLConnection conn = null;
            try {
                URL u = new URL(url);
                conn = (HttpURLConnection) u.openConnection();
                conn.setConnectTimeout(5000);
                int rt = readTimeoutMs > 0 ? readTimeoutMs : 45000;
                if (rt < 2000) rt = 2000;
                if (rt > 120000) rt = 120000;
                conn.setReadTimeout(rt);
                String m = method == null || method.isEmpty() ? "GET" : method.trim().toUpperCase();
                boolean sendBody = "POST".equals(m) || "PUT".equals(m) || "PATCH".equals(m);
                conn.setRequestMethod("POST".equals(m) || "PATCH".equals(m) ? "POST" : m);
                if ("PATCH".equals(m)) conn.setRequestProperty("X-HTTP-Method-Override", "PATCH");
                if (key != null && !key.isEmpty()) conn.setRequestProperty("X-QB-Key", key);
                if (sendBody) {
                    conn.setDoOutput(true);
                    conn.setRequestProperty("Content-Type", "application/json; charset=utf-8");
                    byte[] out = (body == null || body.isEmpty() ? "{}" : body).getBytes("UTF-8");
                    conn.setFixedLengthStreamingMode(out.length);
                    OutputStream os = conn.getOutputStream();
                    os.write(out);
                    os.close();
                }
                int code = conn.getResponseCode();
                InputStream is = (code >= 200 && code < 300) ? conn.getInputStream() : conn.getErrorStream();
                String text = readAll(is);
                return text == null ? "" : text;
            } catch (Exception e) {
                JSONObject o = new JSONObject();
                try { o.put("__error", e.getClass().getSimpleName() + ": " + e.getMessage()); } catch (Exception ignored) {}
                return o.toString();
            } finally {
                if (conn != null) conn.disconnect();
            }
        }

        @JavascriptInterface
        public String lanFetch(String url, String method, String body, String key) {
            return lanFetchWithTimeout(url, method, body, key, 45000);
        }

        /** 异步版局域网请求：放到后台线程，避免点设备后把 WebView 界面卡住 */
        @JavascriptInterface
        public void lanFetchAsync(final String url, final String method, final String body, final String key, final int timeoutMs, final String cbId) {
            new Thread(new Runnable() {
                @Override public void run() {
                    String out;
                    try {
                        out = lanFetchWithTimeout(url, method, body, key, timeoutMs);
                    } catch (Throwable t) {
                        try {
                            JSONObject o = new JSONObject();
                            o.put("__error", t.getClass().getSimpleName() + ": " + t.getMessage());
                            out = o.toString();
                        } catch (Exception ignored) { out = "{\"__error\":\"连接失败\"}"; }
                    }
                    final String text = out == null ? "" : out;
                    ui.post(new Runnable() {
                        @Override public void run() {
                            try {
                                if (web != null) {
                                    web.evaluateJavascript("window.__qbLanFetchDone&&window.__qbLanFetchDone(" +
                                            JSONObject.quote(cbId) + "," + JSONObject.quote(text) + ")", null);
                                }
                            } catch (Exception ignored) {}
                        }
                    });
                }
            }).start();
        }

        /** 异步版局域网搜索：UDP 等待放到后台线程，界面不会停住 */
        @JavascriptInterface
        public void lanScanAsync(final String cbId) {
            new Thread(new Runnable() {
                @Override public void run() {
                    String out;
                    try {
                        out = LanDiscovery.scan();
                    } catch (Throwable t) {
                        out = "[]";
                    }
                    final String text = out == null ? "[]" : out;
                    ui.post(new Runnable() {
                        @Override public void run() {
                            try {
                                if (web != null) {
                                    web.evaluateJavascript("window.__qbLanScanDone&&window.__qbLanScanDone(" +
                                            JSONObject.quote(cbId) + "," + JSONObject.quote(text) + ")", null);
                                }
                            } catch (Exception ignored) {}
                        }
                    });
                }
            }).start();
        }

        @JavascriptInterface
        public String server() {
            return prefs().getString(KEY_SERVER, defaultServer());
        }

        @JavascriptInterface
        public void setServer(String url) {
            String v = url == null ? "" : url.trim();
            while (v.endsWith("/")) v = v.substring(0, v.length() - 1);
            prefs().edit().putString(KEY_SERVER, v).apply();
        }

        @JavascriptInterface
        public void ready() {
            ui.post(new Runnable() {
                @Override public void run() { hideMask(); }
            });
        }

        @JavascriptInterface
        public void setTheme(final String theme) {
            ui.post(new Runnable() {
                @Override public void run() { applyChrome("dark".equals(theme)); }
            });
        }

        /** Android 8+ 需要单独允许“安装未知应用”，否则更新包打不开安装器。 */
        @JavascriptInterface
        public boolean canInstall() {
            try {
                if (Build.VERSION.SDK_INT >= 26) {
                    return getPackageManager().canRequestPackageInstalls();
                }
            } catch (Exception e) {
                return false;
            }
            return true;
        }

        @JavascriptInterface
        public void openInstallSettings() {
            ui.post(new Runnable() {
                @Override public void run() {
                    try {
                        Intent i;
                        if (Build.VERSION.SDK_INT >= 26) {
                            i = new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:" + getPackageName()));
                        } else {
                            i = new Intent(Settings.ACTION_SECURITY_SETTINGS);
                        }
                        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                        startActivity(i);
                    } catch (Exception e) {
                        Toast.makeText(MainActivity.this, "打不开安装权限设置，请到系统设置里允许安装未知应用", Toast.LENGTH_LONG).show();
                    }
                }
            });
        }

        @JavascriptInterface
        public String version() {
            try {
                return getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
            } catch (Exception e) {
                return "";
            }
        }

        @JavascriptInterface
        public void checkUpdate() {
            if (updater != null) updater.check();
        }

        @JavascriptInterface
        public void downloadUpdate(String url, String tag) {
            if (updater != null) updater.download(url, tag);
        }

        /** 把当前账号的 localStorage 数据和 docs/ 原件打成一个 ZIP，放到下载目录。 */
        @JavascriptInterface
        public void exportAllData(final String json) {
            new Thread(new Runnable() {
                @Override public void run() {
                    String out;
                    try {
                        out = exportDataZip(json == null ? "{}" : json).toString();
                    } catch (Throwable t) {
                        try {
                            JSONObject o = new JSONObject();
                            o.put("ok", false);
                            o.put("error", t.getClass().getSimpleName() + ": " + t.getMessage());
                            out = o.toString();
                        } catch (Exception ignored) {
                            out = "{\"ok\":false,\"error\":\"导出失败\"}";
                        }
                    }
                    final String payload = out;
                    ui.post(new Runnable() {
                        @Override public void run() {
                            try {
                                if (web != null) {
                                    web.evaluateJavascript(
                                            "window.__qbExportDone&&window.__qbExportDone(" +
                                                    JSONObject.quote(payload) + ")", null);
                                }
                            } catch (Exception ignored) {}
                        }
                    });
                }
            }).start();
        }

        @JavascriptInterface
        public void installUpdate() {
            if (updater != null) updater.installLocal();
        }

        @JavascriptInterface
        public String sharedInfo() {
            return sharedInfoJson();
        }

        @JavascriptInterface
        public void clearShared(String token) {
            synchronized (sharedItems) {
                for (int i = sharedItems.size() - 1; i >= 0; i--) {
                    SharedItem it = sharedItems.get(i);
                    if (it.token.equals(token)) {
                        if (it.file != null) it.file.delete();
                        sharedItems.remove(i);
                    }
                }
            }
        }

        @JavascriptInterface
        public void openDoc(String url, String name) {
            downloadAndOpen(url, name);
        }

        /** 把网页里存在本机的文件写到私有目录，再交给 WPS / 系统阅读器打开。
         *  分块写：先 Begin 建文件，再 Append 一片片追加，最后 End 拉起外部应用，
         *  这样几十 MB 的 PDF 也不会因为一次传一个大字符串而卡死。 */
        @JavascriptInterface
        public String openLocalDocBegin(String name) {
            try {
                File out = new File(docsDir(), safeName(name));
                FileOutputStream fos = new FileOutputStream(out, false);
                fos.write(new byte[0]);
                fos.close();
                JSONObject o = new JSONObject();
                o.put("ok", true);
                o.put("size", out.length());
                return o.toString();
            } catch (Exception e) {
                return err("准备文件失败：" + e.getMessage());
            }
        }

        @JavascriptInterface
        public String appendLocalDoc(String name, String base64) {
            try {
                File out = new File(docsDir(), safeName(name));
                byte[] bytes = Base64.decode(base64 == null ? "" : base64, Base64.DEFAULT);
                FileOutputStream fos = new FileOutputStream(out, true);
                fos.write(bytes);
                fos.close();
                JSONObject o = new JSONObject();
                o.put("ok", true);
                o.put("size", out.length());
                return o.toString();
            } catch (Exception e) {
                return err("写入失败：" + e.getMessage());
            }
        }

        @JavascriptInterface
        public String openLocalDocEnd(String name, String mime) {
            try {
                File out = new File(docsDir(), safeName(name));
                if (!out.exists() || out.length() < 1) throw new RuntimeException("空文件");
                final Uri uri = DocProvider.uriFor(out);
                final String m = (mime == null || mime.isEmpty()) ? mimeForName(out.getName()) : mime;
                final Intent view = new Intent(Intent.ACTION_VIEW);
                view.setDataAndType(uri, m);
                view.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION
                        | Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                        | Intent.FLAG_ACTIVITY_NEW_TASK);
                // 排除自己：本应用也注册了 VIEW 意图，不排掉的话会「自己打开自己」，
                // 弹回本应用的「导入分享内容」页，看起来像打开失败。
                PackageManager pm = getPackageManager();
                List<ResolveInfo> all = pm.queryIntentActivities(view, 0);
                final List<ComponentName> exclude = new ArrayList<>();
                for (ResolveInfo ri : all) {
                    String pkg = ri.activityInfo.packageName;
                    if (getPackageName().equals(pkg)) {
                        exclude.add(new ComponentName(pkg, ri.activityInfo.name));
                    }
                }
                if (all.size() - exclude.size() <= 0) {
                    JSONObject o = new JSONObject();
                    o.put("ok", false);
                    o.put("error", "没有能打开这种文件的应用，装个 WPS 再试");
                    return o.toString();
                }
                ui.post(new Runnable() {
                    @Override public void run() {
                        try {
                            Intent chooser = Intent.createChooser(view, "用其他应用打开");
                            chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                            if (!exclude.isEmpty()) {
                                chooser.putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS,
                                        exclude.toArray(new ComponentName[0]));
                            }
                            startActivity(chooser);
                        } catch (Exception e) {
                            Toast.makeText(MainActivity.this, "没有能打开这种文件的应用", Toast.LENGTH_SHORT).show();
                        }
                    }
                });
                JSONObject o = new JSONObject();
                o.put("ok", true);
                o.put("file", out.getName());
                o.put("mtime", out.lastModified());
                o.put("size", out.length());
                return o.toString();
            } catch (Exception e) {
                return err("打开失败：" + e.getMessage());
            }
        }

        /** 外部应用改完文件没：返回大小和修改时间 */
        @JavascriptInterface
        public String docStat(String name) {
            JSONObject o = new JSONObject();
            try {
                File f = new File(docsDir(), safeName(name));
                o.put("ok", f.exists());
                o.put("size", f.exists() ? f.length() : 0);
                o.put("mtime", f.exists() ? f.lastModified() : 0);
            } catch (Exception e) {
                try { o.put("ok", false); } catch (Exception ignored) {}
            }
            return o.toString();
        }

        /** 分块把外部改好的文件读回网页，避免一次传几十 MB 的字符串 */
        @JavascriptInterface
        public String readDocChunk(String name, int offset, int length) {
            JSONObject o = new JSONObject();
            try {
                File f = new File(docsDir(), safeName(name));
                if (!f.exists() || f.length() < 1) { o.put("ok", false); return o.toString(); }
                int len = length > 0 ? length : 1024 * 1024;
                java.io.RandomAccessFile raf = new java.io.RandomAccessFile(f, "r");
                long pos = Math.max(0, offset);
                if (pos > raf.length()) pos = raf.length();
                raf.seek(pos);
                if (len > raf.length() - pos) len = (int) (raf.length() - pos);
                byte[] buf = new byte[Math.max(0, len)];
                int read = buf.length > 0 ? raf.read(buf) : 0;
                raf.close();
                o.put("ok", true);
                o.put("data", read > 0 ? Base64.encodeToString(buf, 0, read, Base64.NO_WRAP) : "");
                o.put("read", Math.max(0, read));
                o.put("total", f.length());
            } catch (Exception e) {
                try { o.put("ok", false); o.put("error", e.getMessage()); } catch (Exception ignored) {}
            }
            return o.toString();
        }

        /** 导入资料：分块写进 docs/，不再把文件塞进网页数据库 */
        @JavascriptInterface
        public String saveDocBegin(String name) {
            try {
                File out = new File(docsDir(), safeName(name));
                FileOutputStream fos = new FileOutputStream(out, false);
                fos.write(new byte[0]);
                fos.close();
                JSONObject o = new JSONObject();
                o.put("ok", true);
                return o.toString();
            } catch (Exception e) {
                return err("准备文件失败：" + e.getMessage());
            }
        }

        @JavascriptInterface
        public String saveDocChunk(String name, String base64) {
            try {
                File out = new File(docsDir(), safeName(name));
                byte[] bytes = Base64.decode(base64 == null ? "" : base64, Base64.DEFAULT);
                FileOutputStream fos = new FileOutputStream(out, true);
                fos.write(bytes);
                fos.close();
                JSONObject o = new JSONObject();
                o.put("ok", true);
                o.put("size", out.length());
                return o.toString();
            } catch (Exception e) {
                return err("写入失败：" + e.getMessage());
            }
        }

        /** 收尾：只回大小和时间，不拉起任何外部应用 */
        @JavascriptInterface
        public String saveDocFinish(String name) {
            try {
                File out = new File(docsDir(), safeName(name));
                if (!out.exists()) throw new RuntimeException("文件没写成功");
                JSONObject o = new JSONObject();
                o.put("ok", true);
                o.put("file", out.getName());
                o.put("size", out.length());
                o.put("mtime", out.lastModified());
                return o.toString();
            } catch (Exception e) {
                return err("保存失败：" + e.getMessage());
            }
        }

        /** 删资料：先挪进 trash/，30 天后才真删 */
        @JavascriptInterface
        public String trashDoc(String name) {
            try {
                File src = new File(docsDir(), safeName(name));
                JSONObject o = new JSONObject();
                if (!src.exists()) { o.put("ok", true); o.put("moved", false); return o.toString(); }
                File dst = new File(trashDir(), safeName(name));
                if (dst.exists()) dst.delete();
                boolean ok = src.renameTo(dst);
                o.put("ok", ok);
                o.put("moved", ok);
                return o.toString();
            } catch (Exception e) {
                return err("移入垃圾站失败：" + e.getMessage());
            }
        }

        @JavascriptInterface
        public String restoreDoc(String name) {
            try {
                File src = new File(trashDir(), safeName(name));
                JSONObject o = new JSONObject();
                if (!src.exists()) { o.put("ok", true); o.put("moved", false); return o.toString(); }
                File dst = new File(docsDir(), safeName(name));
                boolean ok = src.renameTo(dst);
                o.put("ok", ok);
                o.put("moved", ok);
                return o.toString();
            } catch (Exception e) {
                return err("还原失败：" + e.getMessage());
            }
        }

        @JavascriptInterface
        public String purgeDoc(String name) {
            try {
                File f = new File(trashDir(), safeName(name));
                JSONObject o = new JSONObject();
                o.put("ok", !f.exists() || f.delete());
                return o.toString();
            } catch (Exception e) {
                return err("删除失败：" + e.getMessage());
            }
        }

        /** 列 docs/ 里的文件：文件还在、库里没了的那种，能扫出来重新入库 */
        @JavascriptInterface
        public String listDocs() {
            try {
                JSONArray arr = new JSONArray();
                File[] fs = docsDir().listFiles();
                if (fs != null) {
                    for (File f : fs) {
                        if (!f.isFile()) continue;
                        JSONObject o = new JSONObject();
                        o.put("name", f.getName());
                        o.put("size", f.length());
                        o.put("mtime", f.lastModified());
                        arr.put(o);
                    }
                }
                JSONObject root = new JSONObject();
                root.put("ok", true);
                root.put("dir", docsDir().getAbsolutePath());
                root.put("files", arr);
                return root.toString();
            } catch (Exception e) {
                return err("列文件失败：" + e.getMessage());
            }
        }

        /** 「我的」页显示存储路径用 */
        @JavascriptInterface
        public String docsDirPath() {
            try {
                JSONObject o = new JSONObject();
                o.put("ok", true);
                o.put("path", docsDir().getAbsolutePath());
                o.put("trash", trashDir().getAbsolutePath());
                return o.toString();
            } catch (Exception e) {
                return err(e.getMessage());
            }
        }

        // ── 运行日志 ────────────────────────────────────────────────
        /** 追加一行日志：按天分文件，单日超 1 MB 只留最新 512 KB，30 天自动清 */
        @JavascriptInterface
        public String logLine(String level, String msg) {
            try {
                long now = System.currentTimeMillis();
                File f = new File(logsDir(), logFileName(now));
                String lv = (level == null || level.isEmpty()) ? "I" : level.substring(0, 1).toUpperCase();
                String line = new SimpleDateFormat("MM-dd HH:mm:ss", Locale.US).format(new Date(now))
                        + " [" + lv + "] " + (msg == null ? "" : msg.replace("\n", " / ")) + "\n";
                FileOutputStream fos = new FileOutputStream(f, true);
                fos.write(line.getBytes("UTF-8"));
                fos.close();
                if (f.length() > LOG_DAY_MAX) trimLog(f);
                if (now - lastLogPrune > 6L * 60 * 60 * 1000) {
                    lastLogPrune = now;
                    pruneLogs();
                }
                return "{\"ok\":true}";
            } catch (Exception e) {
                return err("写日志失败：" + e.getMessage());
            }
        }

        /** 读最近日志，给「我的」页的日志弹窗用 */
        @JavascriptInterface
        public String logRead(int maxLines) {
            try {
                int limit = maxLines <= 0 ? 300 : Math.min(maxLines, 2000);
                File[] fs = logFiles();
                StringBuilder all = new StringBuilder();
                // 从最新往前读，够行数就停，别把 30 天全读进来
                for (int i = fs.length - 1; i >= 0; i--) {
                    if (!fs[i].isFile()) continue;
                    all.insert(0, readTextFile(fs[i]));
                    if (all.length() > limit * 240 + 100000) break;
                }
                String[] lines = all.toString().split("\n");
                int from = Math.max(0, lines.length - limit);
                StringBuilder out = new StringBuilder();
                for (int i = from; i < lines.length; i++) out.append(lines[i]).append('\n');
                JSONObject o = new JSONObject();
                o.put("ok", true);
                o.put("text", out.toString());
                o.put("lines", lines.length - from);
                o.put("days", LOG_KEEP_DAYS);
                o.put("path", logsDir().getAbsolutePath());
                return o.toString();
            } catch (Exception e) {
                return err("读日志失败：" + e.getMessage());
            }
        }

        /** 「我的」页显示日志占用：文件数、总大小、保留天数 */
        @JavascriptInterface
        public String logInfo() {
            try {
                File[] fs = logsDir().listFiles();
                long size = 0;
                int files = 0;
                if (fs != null) {
                    for (File f : fs) {
                        if (f.isFile()) { files++; size += f.length(); }
                    }
                }
                JSONObject o = new JSONObject();
                o.put("ok", true);
                o.put("path", logsDir().getAbsolutePath());
                o.put("files", files);
                o.put("size", size);
                o.put("days", LOG_KEEP_DAYS);
                o.put("dayMax", LOG_DAY_MAX);
                o.put("dayKeep", LOG_DAY_KEEP);
                return o.toString();
            } catch (Exception e) {
                return err("统计日志失败：" + e.getMessage());
            }
        }

        /** 读最近 N 天日志（问题反馈用），按行数和总量截取，优先保留最新内容 */
        @JavascriptInterface
        public String logRecent(int days, int maxLines) {
            try {
                int d = days <= 0 ? 7 : Math.min(days, LOG_KEEP_DAYS);
                int limit = maxLines <= 0 ? 5000 : Math.min(maxLines, 8000);
                long cutoff = System.currentTimeMillis() - d * 24L * 60 * 60 * 1000;
                File[] fs = logFiles();
                StringBuilder all = new StringBuilder();
                int usedFiles = 0;
                for (int i = fs.length - 1; i >= 0; i--) {
                    if (!fs[i].isFile()) continue;
                    if (fs[i].lastModified() < cutoff) continue;
                    if (all.length() >= 700000) break;
                    all.insert(0, readTextFile(fs[i]));
                    usedFiles++;
                }
                String[] lines = all.toString().split("\n");
                int from = Math.max(0, lines.length - limit);
                StringBuilder out = new StringBuilder();
                for (int i = from; i < lines.length; i++) out.append(lines[i]).append('\n');
                JSONObject o = new JSONObject();
                o.put("ok", true);
                o.put("text", out.toString());
                o.put("lines", lines.length - from);
                o.put("days", d);
                o.put("files", usedFiles);
                return o.toString();
            } catch (Exception e) {
                return err("读日志失败：" + e.getMessage());
            }
        }

        @JavascriptInterface
        public String logClear() {
            try {
                File[] fs = logsDir().listFiles();
                if (fs != null) {
                    for (File f : fs) if (f.isFile()) f.delete();
                }
                return "{\"ok\":true}";
            } catch (Exception e) {
                return err("清空日志失败：" + e.getMessage());
            }
        }

        @JavascriptInterface
        public void openUrl(String url) {
            try {
                Intent i = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                startActivity(i);
            } catch (Exception e) {
                Toast.makeText(MainActivity.this, "打不开链接", Toast.LENGTH_SHORT).show();
            }
        }

        /** assets 里带了 server-cert.cer 时，只信任这一张证书（证书固定）；没有则返回 null，按系统 CA 校验。 */
        private SSLSocketFactory pinnedTls() {
            try {
                X509Certificate cert;
                InputStream in = getAssets().open("server-cert.cer");
                try {
                    cert = (X509Certificate) CertificateFactory.getInstance("X.509").generateCertificate(in);
                } finally {
                    in.close();
                }
                KeyStore ks = KeyStore.getInstance(KeyStore.getDefaultType());
                ks.load(null, null);
                ks.setCertificateEntry("quizbook", cert);
                TrustManagerFactory tmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
                tmf.init(ks);
                SSLContext ctx = SSLContext.getInstance("TLS");
                ctx.init(null, tmf.getTrustManagers(), null);
                Log.i(TAG, "启用内置证书固定：" + cert.getSubjectX500Principal().getName());
                return ctx.getSocketFactory();
            } catch (Exception e) {
                // 没有内置证书：公共 CA 的 https 走系统信任；自签服务器会握手失败并提示
                return null;
            }
        }

        @JavascriptInterface
        public String api(String path, String method, String body, String token) {
            String base = server();
            if (base == null || base.isEmpty()) {
                return err("服务器地址为空，请在「我的」里设置");
            }
            HttpURLConnection conn = null;
            try {
                URL url = new URL(base + path);
                conn = (HttpURLConnection) url.openConnection();
                if (conn instanceof HttpsURLConnection) {
                    SSLSocketFactory pinned = pinnedTls();
                    if (pinned != null) {
                        ((HttpsURLConnection) conn).setSSLSocketFactory(pinned);
                        // 证书已固定：只认这一张，主机名/IP 变了无需重新签证书，因此跳过主机名校验
                        ((HttpsURLConnection) conn).setHostnameVerifier(new javax.net.ssl.HostnameVerifier() {
                            @Override public boolean verify(String host, javax.net.ssl.SSLSession session) { return true; }
                        });
                    }
                }
                conn.setConnectTimeout(15000);
                conn.setReadTimeout(30000);
                if (token != null && !token.isEmpty()) conn.setRequestProperty("Authorization", "Bearer " + token);
                String m = method == null ? "GET" : method.trim().toUpperCase();
                boolean sendBody = "POST".equals(m) || "PATCH".equals(m) || "PUT".equals(m);
                if ("PATCH".equals(m)) {
                    // HttpURLConnection 不认 PATCH，借用 POST + 覆盖头，服务端会还原成 PATCH
                    conn.setRequestMethod("POST");
                    conn.setRequestProperty("X-HTTP-Method-Override", "PATCH");
                } else {
                    conn.setRequestMethod(m);
                }
                if (sendBody) {
                    conn.setDoOutput(true);
                    conn.setRequestProperty("Content-Type", "application/json; charset=utf-8");
                    byte[] out = (body == null ? "{}" : body).getBytes("UTF-8");
                    conn.setFixedLengthStreamingMode(out.length);
                    OutputStream os = conn.getOutputStream();
                    os.write(out);
                    os.close();
                }
                int code = conn.getResponseCode();
                InputStream is = (code >= 200 && code < 300) ? conn.getInputStream() : conn.getErrorStream();
                String text = readAll(is);
                if (code < 200 || code >= 300) {
                    String msg = text == null ? "" : text;
                    if (msg.length() > 300) msg = msg.substring(0, 300);
                    return err("HTTP " + code + " " + msg);
                }
                return text == null ? "{}" : text;
            } catch (Exception e) {
                return err(e.getClass().getSimpleName() + ": " + e.getMessage());
            } finally {
                if (conn != null) conn.disconnect();
            }
        }

        /** 异步版 api：网络请求放到后台线程，结果回调给网页，避免把 WebView 界面线程卡住 */
        @JavascriptInterface
        public void apiAsync(final String path, final String method, final String body, final String token, final String cbId) {
            new Thread(new Runnable() {
                @Override public void run() {
                    String out;
                    try {
                        out = api(path, method, body, token);
                    } catch (Throwable t) {
                        out = err(t.getClass().getSimpleName() + ": " + t.getMessage());
                    }
                    final String text = out == null ? "{}" : out;
                    ui.post(new Runnable() {
                        @Override public void run() {
                            try {
                                if (web != null) {
                                    web.evaluateJavascript("window.__qbApiDone&&window.__qbApiDone(" +
                                            JSONObject.quote(cbId) + "," + JSONObject.quote(text) + ")", null);
                                }
                            } catch (Exception ignored) {}
                        }
                    });
                }
            }).start();
        }
    }

    /** 局域网同步服务：只做 HTTP 收发，业务交给网页里的 JS。 */
    private void ensureLanServer() {
        if (lanServer != null) return;
        lanServer = new LanServer(new LanServer.Dispatcher() {
            @Override public void dispatch(final long id, String method, String path, String bodyBase64, String keyHeader) {
                final String js = "window.__qbLanHandle?window.__qbLanHandle(" + id + "," +
                        JSONObject.quote(method) + "," + JSONObject.quote(path) + "," +
                        JSONObject.quote(bodyBase64) + "," + JSONObject.quote(keyHeader == null ? "" : keyHeader) + "):0";
                ui.post(new Runnable() {
                    @Override public void run() {
                        try {
                            if (web != null) web.evaluateJavascript(js, null);
                        } catch (Exception ignored) {}
                    }
                });
            }
        });
    }

    private void downloadAndOpen(final String url, final String rawName) {
        final String name = safeName(rawName);
        new Thread(new Runnable() {
            @Override public void run() {
                try {
                    File base = getExternalFilesDir(null);
                    if (base == null) base = getFilesDir();
                    File dir = new File(base, "docs");
                    if (!dir.exists()) dir.mkdirs();
                    File out = new File(dir, name);
                    HttpURLConnection conn = (HttpURLConnection) new URL(url).openConnection();
                    conn.setConnectTimeout(10000);
                    conn.setReadTimeout(30000);
                    conn.setRequestProperty("User-Agent", "quizbook");
                    conn.setInstanceFollowRedirects(true);
                    int code = conn.getResponseCode();
                    if (code != 200) throw new RuntimeException("HTTP " + code);
                    InputStream in = conn.getInputStream();
                    FileOutputStream fos = new FileOutputStream(out);
                    byte[] buf = new byte[8192];
                    int n;
                    while ((n = in.read(buf)) > 0) fos.write(buf, 0, n);
                    fos.close();
                    in.close();
                    conn.disconnect();
                    if (out.length() < 1) throw new RuntimeException("空文件");
                    final Uri uri = DocProvider.uriFor(out);
                    final String mime = mimeForName(name);
                    ui.post(new Runnable() {
                        @Override public void run() {
                            Intent i = new Intent(Intent.ACTION_VIEW);
                            i.setDataAndType(uri, mime);
                            i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
                            try {
                                startActivity(Intent.createChooser(i, "用其他应用打开"));
                            } catch (Exception e) {
                                Toast.makeText(MainActivity.this, "没有能打开这种文件的应用", Toast.LENGTH_SHORT).show();
                            }
                        }
                    });
                } catch (Exception e) {
                    ui.post(new Runnable() {
                        @Override public void run() {
                            Toast.makeText(MainActivity.this, "下载失败：" + e.getMessage(), Toast.LENGTH_SHORT).show();
                        }
                    });
                }
            }
        }).start();
    }

    private File docsDir() {
        File base = getExternalFilesDir(null);
        if (base == null) base = getFilesDir();
        File dir = new File(base, "docs");
        if (!dir.exists()) dir.mkdirs();
        return dir;
    }

    /** 导出当前账号的 JSON 和 docs/ 原件，返回给网页展示保存位置。 */
    private JSONObject exportDataZip(String json) throws Exception {
        String stamp = new SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(new Date());
        String name = "QuizBook-export-" + stamp + ".zip";
        File temp = new File(getCacheDir(), name);
        int fileCount = 0;
        ZipOutputStream zos = new ZipOutputStream(new java.io.BufferedOutputStream(
                new FileOutputStream(temp)));
        try {
            ZipEntry data = new ZipEntry("data.json");
            zos.putNextEntry(data);
            zos.write(json.getBytes(StandardCharsets.UTF_8));
            zos.closeEntry();
            fileCount = addDirToZip(zos, docsDir(), "docs/");
        } finally {
            zos.close();
        }

        long size = temp.length();
        String path;
        try {
            path = publishExport(temp, name);
        } finally {
            if (temp.exists()) temp.delete();
        }

        JSONObject payload = new JSONObject(json);
        JSONObject data = payload.optJSONObject("data");
        JSONArray records = data == null ? null : data.optJSONArray("records");
        JSONArray files = data == null ? null : data.optJSONArray("filesCache");
        JSONObject out = new JSONObject();
        out.put("ok", true);
        out.put("name", name);
        out.put("path", path);
        out.put("size", size);
        out.put("fileCount", fileCount);
        out.put("recordCount", records == null ? 0 : records.length());
        out.put("metaFileCount", files == null ? 0 : files.length());
        return out;
    }

    /** 把 docs/ 递归写进 ZIP；返回写入的原件数量。 */
    private int addDirToZip(ZipOutputStream zos, File dir, String prefix) throws Exception {
        File[] list = dir.listFiles();
        if (list == null) return 0;
        Arrays.sort(list, new Comparator<File>() {
            @Override public int compare(File a, File b) {
                return a.getName().compareTo(b.getName());
            }
        });
        int count = 0;
        byte[] buffer = new byte[64 * 1024];
        for (File file : list) {
            if (file.isDirectory()) {
                count += addDirToZip(zos, file, prefix + file.getName() + "/");
                continue;
            }
            if (!file.isFile()) continue;
            ZipEntry entry = new ZipEntry(prefix + file.getName());
            zos.putNextEntry(entry);
            FileInputStream in = new FileInputStream(file);
            try {
                int n;
                while ((n = in.read(buffer)) > 0) zos.write(buffer, 0, n);
            } finally {
                in.close();
                zos.closeEntry();
            }
            count++;
        }
        return count;
    }

    /**
     * Android 10+ 走 MediaStore 写入公共“下载/QuizBook”，不需要存储权限；
     * 更老的系统写应用自己的外部下载目录，避免申请写公共存储权限。
     */
    private String publishExport(File source, String name) throws Exception {
        if (Build.VERSION.SDK_INT >= 29) {
            ContentValues values = new ContentValues();
            values.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
            values.put(MediaStore.MediaColumns.MIME_TYPE, "application/zip");
            values.put(MediaStore.MediaColumns.RELATIVE_PATH,
                    Environment.DIRECTORY_DOWNLOADS + "/QuizBook");
            values.put(MediaStore.MediaColumns.IS_PENDING, 1);
            Uri uri = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
            if (uri == null) throw new Exception("无法创建下载文件");
            boolean ok = false;
            try {
                OutputStream out = getContentResolver().openOutputStream(uri);
                if (out == null) throw new Exception("无法写入下载文件");
                try {
                    copyFile(source, out);
                } finally {
                    out.close();
                }
                ContentValues done = new ContentValues();
                done.put(MediaStore.MediaColumns.IS_PENDING, 0);
                getContentResolver().update(uri, done, null, null);
                ok = true;
                return "下载/QuizBook/" + name;
            } finally {
                if (!ok) {
                    try { getContentResolver().delete(uri, null, null); } catch (Exception ignored) {}
                }
            }
        }

        File base = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS);
        if (base == null) base = getFilesDir();
        File dir = new File(base, "QuizBook");
        if (!dir.exists() && !dir.mkdirs()) throw new Exception("无法创建导出目录");
        File out = new File(dir, name);
        FileOutputStream fos = new FileOutputStream(out);
        try {
            copyFile(source, fos);
        } finally {
            fos.close();
        }
        return out.getAbsolutePath();
    }

    private void copyFile(File source, OutputStream out) throws Exception {
        FileInputStream in = new FileInputStream(source);
        try {
            byte[] buffer = new byte[64 * 1024];
            int n;
            while ((n = in.read(buffer)) > 0) out.write(buffer, 0, n);
            out.flush();
        } finally {
            in.close();
        }
    }

    /** 垃圾站：删掉的资料先挪到这里，满 30 天才真删 */
    private File trashDir() {
        File dir = new File(docsDir(), "trash");
        if (!dir.exists()) dir.mkdirs();
        return dir;
    }

    /** 运行日志目录：应用私有 files/logs，卸载一起消失 */
    private File logsDir() {
        File dir = new File(getFilesDir(), "logs");
        if (!dir.exists()) dir.mkdirs();
        return dir;
    }

    private String logFileName(long now) {
        return "app-" + new SimpleDateFormat("yyyy-MM-dd", Locale.US).format(new Date(now)) + ".log";
    }

    /** 按文件名升序（等于按日期升序） */
    private File[] logFiles() {
        File[] fs = logsDir().listFiles();
        if (fs == null) fs = new File[0];
        Arrays.sort(fs, new Comparator<File>() {
            @Override public int compare(File a, File b) { return a.getName().compareTo(b.getName()); }
        });
        return fs;
    }

    private String readTextFile(File f) {
        try {
            return readAll(new FileInputStream(f));
        } catch (Exception e) {
            return "";
        }
    }

    /** 单日文件超上限：只留文件尾部 LOG_DAY_KEEP 字节，并从整行开始 */
    private void trimLog(File f) throws Exception {
        long len = f.length();
        long start = len - LOG_DAY_KEEP;
        if (start < 0) start = 0;
        byte[] keep = new byte[(int) (len - start)];
        RandomAccessFile raf = new RandomAccessFile(f, "r");
        raf.seek(start);
        int n = 0;
        while (n < keep.length) {
            int r = raf.read(keep, n, keep.length - n);
            if (r <= 0) break;
            n += r;
        }
        raf.close();
        int off = 0;
        while (off < n && keep[off] != '\n') off++;
        if (off < n) off++;
        FileOutputStream w = new FileOutputStream(f, false);
        w.write(keep, off, n - off);
        w.close();
    }

    /** 删掉超过 30 天的日志文件 */
    private void pruneLogs() {
        File[] fs = logsDir().listFiles();
        if (fs == null) return;
        long cutoff = System.currentTimeMillis() - LOG_KEEP_DAYS * 24L * 60 * 60 * 1000;
        for (File f : fs) {
            if (f.isFile() && f.lastModified() < cutoff) f.delete();
        }
    }

    private String safeName(String name) {
        String n = name == null ? "file" : name.trim();
        if (n.isEmpty()) n = "file";
        n = n.replaceAll("[\\\\/:*?\"<>|\\r\\n]", "_");
        if (n.length() > 100) n = n.substring(0, 100);
        return n;
    }

    private String mimeForName(String name) {
        String n = name.toLowerCase();
        if (n.endsWith(".pdf")) return "application/pdf";
        if (n.endsWith(".docx")) return "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
        if (n.endsWith(".doc")) return "application/msword";
        if (n.endsWith(".png")) return "image/png";
        if (n.endsWith(".jpg") || n.endsWith(".jpeg")) return "image/jpeg";
        if (n.endsWith(".webp")) return "image/webp";
        if (n.endsWith(".txt")) return "text/plain";
        if (n.endsWith(".md")) return "text/markdown";
        if (n.endsWith(".pptx")) return "application/vnd.openxmlformats-officedocument.presentationml.presentation";
        if (n.endsWith(".xlsx")) return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
        return "*/*";
    }

    private String err(String msg) {
        try {
            return "{\"__error\":" + JSONObject.quote(msg == null ? "unknown" : msg) + "}";
        } catch (Exception e) {
            return "{\"__error\":\"unknown\"}";
        }
    }

    private String readAll(InputStream is) {
        if (is == null) return "";
        try {
            ByteArrayOutputStream bos = new ByteArrayOutputStream();
            byte[] buf = new byte[8192];
            int n;
            while ((n = is.read(buf)) >= 0) bos.write(buf, 0, n);
            is.close();
            return new String(bos.toByteArray(), "UTF-8");
        } catch (Exception e) {
            return "";
        }
    }

    private SharedPreferences prefs() {
        return getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    private String defaultServer() {
        try {
            InputStream in = getAssets().open("server.txt");
            ByteArrayOutputStream bos = new ByteArrayOutputStream();
            byte[] buf = new byte[1024];
            int n;
            while ((n = in.read(buf)) >= 0) bos.write(buf, 0, n);
            in.close();
            String s = new String(bos.toByteArray(), "UTF-8").trim();
            return s.isEmpty() ? "http://127.0.0.1:8730" : s;
        } catch (Exception e) {
            return "http://127.0.0.1:8730";
        }
    }
}
