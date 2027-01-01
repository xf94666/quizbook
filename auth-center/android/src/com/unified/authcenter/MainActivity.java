package com.unified.authcenter;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.net.http.SslCertificate;
import android.net.http.SslError;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.webkit.CookieManager;
import android.webkit.JavascriptInterface;
import android.webkit.JsPromptResult;
import android.webkit.JsResult;
import android.webkit.SslErrorHandler;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.URL;
import java.security.MessageDigest;
import java.security.cert.CertificateException;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.UUID;

import javax.net.ssl.HttpsURLConnection;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509TrustManager;

/**
 * 统一账号中心 WebView 壳：多服务器配置（原生页面）+ 远端 /auth/，仅信任内置服务器证书。
 * 深链：authcenter://authorize?...&server=<urlencoded https://host/auth/> ；回跳：slipbook://auth/callback?...
 *
 * 存储（SharedPreferences "authcenter"，键 "servers"）：
 * {"servers":[{"id","name","url"}],"currentId":"..."}
 */
public class MainActivity extends Activity {

    private static final String PREFS = "authcenter";
    private static final String KEY_DATA = "servers";
    private static final String SLIPBOOK_PACKAGE = "com.slipbook.app";
    private static final String HEALTH_PATH = "api/v1/health";

    private WebView web;
    private ProgressBar progress;
    private View configRoot;
    private LinearLayout serverList;
    private EditText nameInput;
    private EditText urlInput;
    private Button backButton;

    private final Handler ui = new Handler(Looper.getMainLooper());

    private final List<ServerEntry> servers = new ArrayList<>();
    private String currentId;
    /** 未配置服务器时暂存待处理的深链（authcenter:// 原文），配置完成后再跳转授权。 */
    private String pendingAuthorizeUri;
    private X509Certificate pinnedCert;

    private static final class ServerEntry {
        String id;
        String name;
        String url;
        String status; // 列表上的检测状态文本
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        applyChrome();

        pinnedCert = loadPinnedCert();
        loadPrefs();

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

        configRoot = buildConfigRoot();
        root.addView(configRoot, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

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

        web.addJavascriptInterface(new NativeAuthBridge(), "NativeAuth");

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
                if (request != null && request.isForMainFrame()) {
                    if (progress != null) progress.setVisibility(View.GONE);
                    String failed = request.getUrl() == null ? "" : request.getUrl().toString();
                    if (view != null && !failed.startsWith("file:///android_asset/")) {
                        // 断网/离线冷启动：远端页面加载失败时展示内置离线状态页（离线 + 刷新状态/切换服务器）
                        view.loadUrl("file:///android_asset/offline.html");
                    }
                }
            }

            @Override
            public void onReceivedSslError(WebView view, SslErrorHandler handler, SslError error) {
                // 证书固定策略不变：仅内置证书匹配才放行，其余一律取消。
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

    // ── 服务器配置存储 ──────────────────────────────────────

    private SharedPreferences prefs() {
        return getSharedPreferences(PREFS, MODE_PRIVATE);
    }

    private void loadPrefs() {
        servers.clear();
        currentId = null;
        String raw = prefs().getString(KEY_DATA, "");
        if (raw != null && !raw.isEmpty()) {
            try {
                JSONObject o = new JSONObject(raw);
                JSONArray arr = o.optJSONArray("servers");
                if (arr != null) {
                    for (int i = 0; i < arr.length(); i++) {
                        JSONObject eo = arr.getJSONObject(i);
                        ServerEntry e = new ServerEntry();
                        e.id = eo.optString("id", UUID.randomUUID().toString());
                        e.name = eo.optString("name", "");
                        e.url = eo.optString("url", "");
                        if (!e.url.isEmpty()) servers.add(e);
                    }
                }
                String cur = o.optString("currentId", "");
                if (!cur.isEmpty()) currentId = cur;
            } catch (Exception ignored) {
            }
        }
        if (currentId != null && findById(currentId) == null) currentId = null;
    }

    private void savePrefs() {
        try {
            JSONObject o = new JSONObject();
            JSONArray arr = new JSONArray();
            for (ServerEntry e : servers) {
                JSONObject eo = new JSONObject();
                eo.put("id", e.id);
                eo.put("name", e.name);
                eo.put("url", e.url);
                arr.put(eo);
            }
            o.put("servers", arr);
            o.put("currentId", currentId == null ? "" : currentId);
            prefs().edit().putString(KEY_DATA, o.toString()).apply();
        } catch (Exception ignored) {
        }
    }

    private ServerEntry findById(String id) {
        if (id == null) return null;
        for (ServerEntry e : servers) if (e.id.equals(id)) return e;
        return null;
    }

    private ServerEntry findByUrl(String url) {
        if (url == null) return null;
        for (ServerEntry e : servers) if (url.equals(e.url)) return e;
        return null;
    }

    private ServerEntry current() {
        return findById(currentId);
    }

    private ServerEntry addServer(String name, String url) {
        ServerEntry e = new ServerEntry();
        e.id = UUID.randomUUID().toString();
        e.name = name == null || name.trim().isEmpty() ? hostOf(url) : name.trim();
        e.url = url;
        servers.add(e);
        return e;
    }

    /** 规范成 https://host[:port]/auth/ 结尾；拒绝 http 明文；保留端口；去掉路径前缀。 */
    static String normalizeUrl(String raw) {
        if (raw == null) return null;
        String t = raw.trim();
        if (t.isEmpty()) return null;
        if (t.startsWith("http://")) return null;
        if (t.startsWith("https://")) t = t.substring(8);
        int slash = t.indexOf('/');
        String hostPort = slash >= 0 ? t.substring(0, slash) : t;
        if (hostPort.isEmpty()) return null;
        String[] hp = hostPort.split(":");
        String host = hp[0];
        if (host.isEmpty()) return null;
        String port = hp.length > 1 ? hp[1] : "";
        StringBuilder out = new StringBuilder("https://").append(host);
        if (!port.isEmpty()) out.append(':').append(port);
        out.append("/auth/");
        return out.toString();
    }

    static String hostOf(String url) {
        try {
            Uri u = Uri.parse(url);
            return u.getHost() == null ? url : u.getHost();
        } catch (Exception e) {
            return url;
        }
    }

    // ── 原生配置页 UI ────────────────────────────────────────

    private View buildConfigRoot() {
        ScrollView scroll = new ScrollView(this);
        scroll.setBackgroundColor(0xFF0B1118);
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        int pad = dp(16);
        box.setPadding(pad, pad, pad, pad);

        TextView title = new TextView(this);
        title.setText("服务器配置");
        title.setTextColor(0xFFFFFFFF);
        title.setTextSize(20);
        title.setPadding(0, 0, 0, dp(8));
        box.addView(title);

        TextView hint = new TextView(this);
        hint.setText("选择或添加统一账号服务器；不同服务器的登录态各自隔离。");
        hint.setTextColor(0xFF9DB2C4);
        hint.setTextSize(13);
        hint.setPadding(0, 0, 0, dp(12));
        box.addView(hint);

        serverList = new LinearLayout(this);
        serverList.setOrientation(LinearLayout.VERTICAL);
        box.addView(serverList);

        nameInput = new EditText(this);
        nameInput.setHint("名称（可选，默认用主机名）");
        nameInput.setTextColor(0xFFFFFFFF);
        nameInput.setHintTextColor(0xFF6B8296);
        box.addView(nameInput);

        urlInput = new EditText(this);
        urlInput.setHint("服务器地址，如 auth.example.com 或 https://host:8443/auth/");
        urlInput.setTextColor(0xFFFFFFFF);
        urlInput.setHintTextColor(0xFF6B8296);
        urlInput.setSingleLine(true);
        box.addView(urlInput);

        Button addButton = new Button(this);
        addButton.setText("保存并切换");
        addButton.setOnClickListener(new View.OnClickListener() {
            @Override public void onClick(View v) { onSaveServer(); }
        });
        box.addView(addButton);

        backButton = new Button(this);
        backButton.setText("返回登录页");
        backButton.setVisibility(View.GONE);
        backButton.setOnClickListener(new View.OnClickListener() {
            @Override public void onClick(View v) { showWebPage(); }
        });
        box.addView(backButton);

        scroll.addView(box);
        return scroll;
    }

    private int dp(int v) {
        return (int) (v * getResources().getDisplayMetrics().density + 0.5f);
    }

    private void showConfigPage() {
        ui.post(new Runnable() {
            @Override public void run() {
                if (web != null) web.setVisibility(View.GONE);
                if (configRoot != null) configRoot.setVisibility(View.VISIBLE);
                if (backButton != null) backButton.setVisibility(servers.isEmpty() ? View.GONE : View.VISIBLE);
                // 首台预填：用内置 server.txt 作为建议地址
                if (urlInput != null && urlInput.getText().length() == 0) {
                    String seed = readAsset("server.txt").trim();
                    String norm = normalizeUrl(seed);
                    if (norm != null) urlInput.setText(norm);
                }
                renderServerList();
            }
        });
    }

    private void showWebPage() {
        ui.post(new Runnable() {
            @Override public void run() {
                if (configRoot != null) configRoot.setVisibility(View.GONE);
                if (web != null) web.setVisibility(View.VISIBLE);
            }
        });
    }

    private void renderServerList() {
        if (serverList == null) return;
        serverList.removeAllViews();
        for (final ServerEntry e : servers) {
            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(dp(12), dp(12), dp(12), dp(12));
            row.setBackgroundColor(e.id.equals(currentId) ? 0xFF1D3345 : 0xFF16202A);
            LinearLayout.LayoutParams rowLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            rowLp.bottomMargin = dp(10);
            row.setLayoutParams(rowLp);

            LinearLayout left = new LinearLayout(this);
            left.setOrientation(LinearLayout.VERTICAL);
            LinearLayout.LayoutParams leftLp = new LinearLayout.LayoutParams(
                    0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
            left.setLayoutParams(leftLp);

            TextView name = new TextView(this);
            name.setText(e.name + (e.id.equals(currentId) ? "  ● 当前" : ""));
            name.setTextColor(0xFFFFFFFF);
            name.setTextSize(15);
            left.addView(name);

            TextView addr = new TextView(this);
            addr.setText(e.url);
            addr.setTextColor(0xFF9DB2C4);
            addr.setTextSize(12);
            left.addView(addr);

            TextView status = new TextView(this);
            String st = e.status == null ? "" : e.status;
            boolean online = st.endsWith(" ms") || st.startsWith("在线");
            boolean bad = st.contains("离线") || st.contains("证书");
            status.setText(st.isEmpty() ? "未检测" : (online && st.endsWith(" ms") ? "在线 · " + st : st));
            status.setTextColor(bad ? 0xFFE07A5F : (online ? 0xFF7FC98B : 0xFF9DB2C4));
            status.setTextSize(12);

            LinearLayout statusRow = new LinearLayout(this);
            statusRow.setOrientation(LinearLayout.HORIZONTAL);
            statusRow.setGravity(Gravity.CENTER_VERTICAL);
            View dot = new View(this);
            GradientDrawable dotBg = new GradientDrawable();
            dotBg.setShape(GradientDrawable.OVAL);
            dotBg.setColor(bad ? 0xFFEF4444 : (online ? 0xFF22C55E : 0xFF9CA3AF));
            dot.setBackground(dotBg);
            LinearLayout.LayoutParams dotLp = new LinearLayout.LayoutParams(dp(8), dp(8));
            dotLp.rightMargin = dp(6);
            statusRow.addView(dot, dotLp);
            statusRow.addView(status);
            left.addView(statusRow);

            row.addView(left);

            Button switchBtn = new Button(this);
            switchBtn.setText("切换");
            switchBtn.setOnClickListener(new View.OnClickListener() {
                @Override public void onClick(View v) { switchTo(e); }
            });
            row.addView(switchBtn);

            Button checkBtn = new Button(this);
            checkBtn.setText("检测");
            checkBtn.setOnClickListener(new View.OnClickListener() {
                @Override public void onClick(View v) { checkHealth(e); }
            });
            row.addView(checkBtn);

            Button delBtn = new Button(this);
            delBtn.setText("删除");
            delBtn.setOnClickListener(new View.OnClickListener() {
                @Override public void onClick(View v) { confirmDelete(e); }
            });
            row.addView(delBtn);

            serverList.addView(row);
        }
    }

    private void onSaveServer() {
        String name = nameInput.getText().toString().trim();
        String addr = urlInput.getText().toString().trim();
        String norm = normalizeUrl(addr);
        if (norm == null) {
            Toast.makeText(this, "地址无效：需 https://host[:port]/auth/，不接受 http 明文", Toast.LENGTH_LONG).show();
            return;
        }
        ServerEntry existing = findByUrl(norm);
        if (existing == null) {
            existing = addServer(name, norm);
        } else {
            existing.name = name.isEmpty() ? hostOf(norm) : name;
        }
        currentId = existing.id;
        savePrefs();

        // 配置完成后再处理之前暂存的深链授权
        if (pendingAuthorizeUri != null) {
            String pending = pendingAuthorizeUri;
            pendingAuthorizeUri = null;
            String auth = processDeepLink(Uri.parse(pending));
            if (auth != null) {
                showWebPage();
                if (web != null) web.loadUrl(auth);
                return;
            }
        }
        showWebPage();
        if (web != null) web.loadUrl(existing.url);
    }

    private void switchTo(ServerEntry e) {
        currentId = e.id;
        savePrefs();
        showWebPage();
        if (web != null) web.loadUrl(e.url);
    }

    private void confirmDelete(final ServerEntry e) {
        if (servers.size() <= 1) {
            Toast.makeText(this, "至少保留一台服务器", Toast.LENGTH_LONG).show();
            return;
        }
        new AlertDialog.Builder(this)
                .setTitle("删除服务器")
                .setMessage("确认删除 " + e.name + "？")
                .setPositiveButton("删除", new DialogInterface.OnClickListener() {
                    @Override public void onClick(DialogInterface dialog, int which) { deleteServer(e); }
                })
                .setNegativeButton("取消", null)
                .show();
    }

    private void deleteServer(ServerEntry e) {
        servers.remove(e);
        if (e.id.equals(currentId)) {
            currentId = servers.isEmpty() ? null : servers.get(0).id;
        }
        savePrefs();
        if (servers.isEmpty()) {
            showConfigPage();
        } else {
            showWebPage();
            if (web != null) web.loadUrl(current().url);
        }
    }

    // ── 健康检测（固定证书校验，不放行不可信证书） ──────────

    /** 用内置固定证书探测指定服务器根地址（与配置页检测同一逻辑）；返回状态文字或延迟 ms。 */
    private String probeServerStatus(String baseUrl) {
        HttpsURLConnection conn = null;
        try {
            URL url = new URL(baseUrl + HEALTH_PATH);
            conn = (HttpsURLConnection) url.openConnection();
            SSLContext ctx = SSLContext.getInstance("TLS");
            ctx.init(null, new TrustManager[]{pinnedTrustManager()}, null);
            conn.setSSLSocketFactory(ctx.getSocketFactory());
            // 主机名校验保持默认（不设置 TrustAll）
            conn.setConnectTimeout(10000);
            conn.setReadTimeout(10000);
            long t0 = System.currentTimeMillis();
            int code = conn.getResponseCode();
            long ms = System.currentTimeMillis() - t0;
            return (code >= 200 && code < 300) ? (ms + " ms") : ("HTTP " + code);
        } catch (javax.net.ssl.SSLException se) {
            return "证书不匹配";
        } catch (Exception ex) {
            return "离线";
        } finally {
            if (conn != null) conn.disconnect();
        }
    }

    private void checkHealth(final ServerEntry e) {
        e.status = "检测中…";
        renderServerList();
        new Thread(new Runnable() {
            @Override public void run() {
                final String s = probeServerStatus(e.url);
                ui.post(new Runnable() {
                    @Override public void run() { e.status = s; renderServerList(); }
                });
            }
        }).start();
    }

    private X509TrustManager pinnedTrustManager() {
        final X509Certificate pinned = pinnedCert;
        return new X509TrustManager() {
            @Override public void checkClientTrusted(X509Certificate[] chain, String authType) { }

            @Override public void checkServerTrusted(X509Certificate[] chain, String authType) throws CertificateException {
                if (pinned == null || chain == null || chain.length == 0) {
                    throw new CertificateException("无内置固定证书");
                }
                try {
                    MessageDigest md = MessageDigest.getInstance("SHA-256");
                    byte[] a = md.digest(chain[0].getEncoded());
                    byte[] b = md.digest(pinned.getEncoded());
                    if (!MessageDigest.isEqual(a, b)) {
                        throw new CertificateException("证书与内置固定证书不匹配");
                    }
                } catch (CertificateException ce) {
                    throw ce;
                } catch (Exception ex) {
                    throw new CertificateException(ex);
                }
            }

            @Override public X509Certificate[] getAcceptedIssuers() { return new X509Certificate[0]; }
        };
    }

    // ── 深链处理 ────────────────────────────────────────────

    private void handleIntent(Intent intent) {
        // 首次未配置任何服务器：先进入原生配置页，记住待处理深链，配置完成后再跳转授权。
        if (servers.isEmpty()) {
            Uri data = intent == null ? null : intent.getData();
            pendingAuthorizeUri = data == null ? null : data.toString();
            showConfigPage();
            return;
        }
        String authorize = processDeepLink(intent.getData());
        if (authorize != null) {
            pendingAuthorizeUri = null;
            showWebPage();
            if (web != null) web.loadUrl(authorize);
            return;
        }
        showWebPage();
        if (web != null) web.loadUrl(current().url);
    }

    /**
     * 解析 authcenter://authorize?...&server=<urlencoded https://host/auth/>。
     * 带 server：规范化后确保在列表中（没有则以主机名/地址为名加入并设为当前）；
     * 无 server：用当前选中服务器；未配置时返回 null（暂存待配置完成后再跳转）。
     * 授权页路径基于所选服务器，不再硬编码地址。
     */
    private String processDeepLink(Uri data) {
        if (data == null) return null;
        if (!"authcenter".equals(data.getScheme())) return null;
        if (!"authorize".equals(data.getHost())) return null;

        String targetUrl = null;
        String serverParam = data.getQueryParameter("server");
        if (serverParam != null && !serverParam.trim().isEmpty()) {
            String norm = normalizeUrl(serverParam);
            if (norm != null) {
                ServerEntry existing = findByUrl(norm);
                if (existing == null) existing = addServer(hostOf(norm), norm);
                targetUrl = existing.url;
                currentId = existing.id;
                savePrefs();
            }
        }
        if (targetUrl == null) {
            ServerEntry cur = current();
            if (cur == null) return null;
            targetUrl = cur.url;
        }

        StringBuilder q = new StringBuilder();
        Set<String> names = data.getQueryParameterNames();
        for (String n : names) {
            if ("server".equals(n)) continue;
            for (String v : data.getQueryParameters(n)) {
                if (q.length() > 0) q.append('&');
                q.append(Uri.encode(n)).append('=').append(Uri.encode(v));
            }
        }
        String auth = targetUrl + "authorize";
        if (q.length() > 0) auth += "?" + q;
        return auth;
    }

    /** WebView 内的 URL 拦截：回跳 SlipBook、内部 authcenter 深链转 https，其余放行。 */
    private boolean handleUri(Uri uri) {
        if (uri == null) return false;
        String scheme = uri.getScheme();
        if (scheme == null) return false;

        if ("slipbook".equals(scheme)) {
            Intent i = new Intent(Intent.ACTION_VIEW, uri);
            i.setPackage(SLIPBOOK_PACKAGE);
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            try {
                startActivity(i);
            } catch (Exception e) {
                Toast.makeText(this, "未安装SlipBook App", Toast.LENGTH_LONG).show();
            }
            return true;
        }

        if ("authcenter".equals(scheme)) {
            String url = processDeepLink(uri);
            if (url != null && web != null) web.loadUrl(url);
            return true;
        }

        if ("http".equals(scheme) || "https".equals(scheme)) {
            return false;
        }

        try {
            Intent i = new Intent(Intent.ACTION_VIEW, uri);
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            startActivity(i);
        } catch (Exception ignored) {
        }
        return true;
    }

    // ── JS 桥（网页可见） ────────────────────────────────────

    public class NativeAuthBridge {

        /** 打开原生服务器配置页。 */
        @JavascriptInterface
        public void openServerConfig() {
            ui.post(new Runnable() {
                @Override public void run() { showConfigPage(); }
            });
        }

        /**
         * 当前服务器完整地址。
         * 返回 JSON：{"ok":true,"id":"...","name":"...","url":"https://host/auth/"}；
         * 未配置服务器时 url/name 缺省。
         */
        @JavascriptInterface
        public String getCurrentServer() {
            JSONObject o = new JSONObject();
            try {
                ServerEntry cur = current();
                o.put("ok", true);
                if (cur != null) {
                    o.put("id", cur.id);
                    o.put("name", cur.name);
                    o.put("url", cur.url);
                }
            } catch (Exception ignored) {
            }
            return o.toString();
        }

        /**
         * 用内置固定证书检测当前服务器连通性（WebView 内 JS fetch 对自签固定证书会失败，故由原生代测）。
         * 返回 JSON：{"ok":true,"status":"online","latencyMs":123} 或 {"ok":false,"status":"offline"}。
         */
        @JavascriptInterface
        public String checkServer() {
            JSONObject o = new JSONObject();
            try {
                ServerEntry cur = current();
                if (cur == null) {
                    o.put("ok", false);
                    o.put("status", "offline");
                    return o.toString();
                }
                String s = probeServerStatus(cur.url);
                if (s.endsWith(" ms")) {
                    long ms = Long.parseLong(s.substring(0, s.length() - 3).trim());
                    o.put("ok", true);
                    o.put("status", "online");
                    o.put("latencyMs", ms);
                } else {
                    o.put("ok", false);
                    o.put("status", "offline");
                }
            } catch (Exception ignored) {
                try { o.put("ok", false); o.put("status", "offline"); } catch (Exception e2) {}
            }
            return o.toString();
        }

        /**
         * 已保存服务器列表。
         * 返回 JSON 数组字符串：[{"id","name","url","current":boolean}, ...]。
         */
        @JavascriptInterface
        public String getServers() {
            JSONArray arr = new JSONArray();
            try {
                for (ServerEntry e : servers) {
                    JSONObject eo = new JSONObject();
                    eo.put("id", e.id);
                    eo.put("name", e.name);
                    eo.put("url", e.url);
                    eo.put("current", e.id.equals(currentId));
                    arr.put(eo);
                }
            } catch (Exception ignored) {
            }
            return arr.toString();
        }
    }

    // ── 既有生命周期与证书固定 ───────────────────────────────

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

    private X509Certificate loadPinnedCert() {
        try (InputStream in = getAssets().open("server-cert.cer")) {
            return (X509Certificate) CertificateFactory.getInstance("X.509").generateCertificate(in);
        } catch (Exception e) {
            return null;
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
        if (configRoot != null && configRoot.getVisibility() == View.VISIBLE) {
            if (servers.isEmpty()) {
                super.onBackPressed();
            } else {
                showWebPage();
            }
            return;
        }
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
