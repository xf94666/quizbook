package com.quizbook.local;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.NetworkInterface;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Enumeration;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;

/**
 * 局域网同步用的极简 HTTP 服务：只负责收请求，真正的业务逻辑交给网页里的 JS 处理。
 * 请求 → evaluateJavascript 交给 JS → JS 调 Native.lanReply 回包 → 这里写回 socket。
 */
public class LanServer {

    public interface Dispatcher {
        void dispatch(long id, String method, String path, String bodyBase64, String keyHeader);
    }

    private static final int MAX_BODY = 12 * 1024 * 1024;
    private static final int MAX_HEAD = 16 * 1024;

    private ServerSocket server;
    private Thread acceptThread;
    private volatile boolean running;
    private int port;
    private final Dispatcher dispatcher;
    private final AtomicLong seq = new AtomicLong();
    private final Map<Long, Waiter> waiters = new ConcurrentHashMap<>();

    private static final class Waiter {
        final CountDownLatch latch = new CountDownLatch(1);
        volatile int status = 200;
        volatile String body = "";
    }

    public LanServer(Dispatcher dispatcher) {
        this.dispatcher = dispatcher;
    }

    public int getPort() { return port; }
    public boolean isRunning() { return running; }

    public synchronized int start(int wantPort) throws IOException {
        stopQuiet();
        server = new ServerSocket(wantPort);
        server.setReuseAddress(true);
        port = server.getLocalPort();
        running = true;
        acceptThread = new Thread(new Runnable() {
            @Override public void run() { acceptLoop(); }
        }, "qb-lan-accept");
        acceptThread.setDaemon(true);
        acceptThread.start();
        return port;
    }

    public synchronized void stop() {
        running = false;
        stopQuiet();
        for (Waiter w : waiters.values()) w.latch.countDown();
        waiters.clear();
    }

    private void stopQuiet() {
        if (server != null) {
            try { server.close(); } catch (IOException ignored) {}
            server = null;
        }
    }

    private void acceptLoop() {
        while (running) {
            try {
                final Socket sock = server.accept();
                Thread t = new Thread(new Runnable() {
                    @Override public void run() { handle(sock); }
                }, "qb-lan-req");
                t.setDaemon(true);
                t.start();
            } catch (IOException e) {
                if (running) {
                    try { Thread.sleep(120); } catch (InterruptedException ignored) {}
                }
            }
        }
    }

    private void handle(Socket sock) {
        try {
            sock.setSoTimeout(30000);
            InputStream in = new BufferedInputStream(sock.getInputStream());
            String head = readHead(in);
            if (head == null) return;
            String[] lines = head.split("\r\n");
            String requestLine = lines[0];
            String[] parts = requestLine.split(" ");
            if (parts.length < 2) return;
            String method = parts[0].toUpperCase();
            String path = parts[1];

            int contentLength = 0;
            String keyHeader = "";
            for (int i = 1; i < lines.length; i++) {
                String line = lines[i];
                int colon = line.indexOf(':');
                if (colon <= 0) continue;
                String name = line.substring(0, colon).trim().toLowerCase();
                String value = line.substring(colon + 1).trim();
                if ("content-length".equals(name)) {
                    try { contentLength = Integer.parseInt(value); } catch (Exception ignored) {}
                } else if ("x-qb-key".equals(name)) {
                    keyHeader = value;
                }
            }
            if (contentLength < 0 || contentLength > MAX_BODY) {
                respond(sock.getOutputStream(), 413, "{\"ok\":false,\"error\":\"请求太大\"}".getBytes(StandardCharsets.UTF_8));
                return;
            }
            byte[] body = readExactly(in, contentLength);
            String bodyB64 = body.length == 0 ? "" : android.util.Base64.encodeToString(body, android.util.Base64.NO_WRAP);

            long id = seq.incrementAndGet();
            Waiter w = new Waiter();
            waiters.put(id, w);
            try {
                dispatcher.dispatch(id, method, path, bodyB64, keyHeader);
            } catch (Exception e) {
                waiters.remove(id);
                respond(sock.getOutputStream(), 500, "{\"ok\":false,\"error\":\"dispatch failed\"}".getBytes(StandardCharsets.UTF_8));
                return;
            }
            boolean done;
            try {
                done = w.latch.await(20, TimeUnit.SECONDS);
            } catch (InterruptedException e) {
                done = false;
            }
            waiters.remove(id);
            if (!done) {
                respond(sock.getOutputStream(), 504, "{\"ok\":false,\"error\":\"处理超时\"}".getBytes(StandardCharsets.UTF_8));
                return;
            }
            byte[] out;
            try {
                out = android.util.Base64.decode(w.body, android.util.Base64.DEFAULT);
            } catch (Exception e) {
                out = "{\"ok\":false,\"error\":\"bad body\"}".getBytes(StandardCharsets.UTF_8);
            }
            respond(sock.getOutputStream(), w.status, out);
        } catch (Exception e) {
            try { sock.close(); } catch (Exception ignored) {}
        }
    }

    private static String readHead(InputStream in) throws IOException {
        ByteArrayOutputStream buf = new ByteArrayOutputStream();
        int b;
        int state = 0;
        while ((b = in.read()) != -1) {
            buf.write(b);
            if (b == '\r' && state == 0) state = 1;
            else if (b == '\n' && state == 1) state = 2;
            else if (b == '\r' && state == 2) state = 3;
            else if (b == '\n' && state == 3) return buf.toString("UTF-8");
            else state = 0;
            if (buf.size() > MAX_HEAD) throw new IOException("header too large");
        }
        return null;
    }

    private static byte[] readExactly(InputStream in, int n) throws IOException {
        byte[] out = new byte[n];
        int off = 0;
        while (off < n) {
            int r = in.read(out, off, n - off);
            if (r < 0) break;
            off += r;
        }
        return out;
    }

    private static void respond(OutputStream os, int status, byte[] body) throws IOException {
        String reason = status == 200 ? "OK" : (status == 403 ? "Forbidden" : (status == 404 ? "Not Found" : "Error"));
        String head = "HTTP/1.1 " + status + " " + reason + "\r\n" +
                "Content-Type: application/json; charset=utf-8\r\n" +
                "Access-Control-Allow-Origin: *\r\n" +
                "Access-Control-Allow-Headers: Content-Type, X-QB-Key\r\n" +
                "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n" +
                "Content-Length: " + body.length + "\r\n" +
                "Connection: close\r\n\r\n";
        os.write(head.getBytes(StandardCharsets.UTF_8));
        os.write(body);
        os.flush();
    }

    /** 让 JS 回包。 */
    public void reply(long id, int status, String bodyBase64) {
        Waiter w = waiters.remove(id);
        if (w == null) return;
        w.status = status;
        w.body = bodyBase64 == null ? "" : bodyBase64;
        w.latch.countDown();
    }

    /** 当前可用的局域网 IPv4 地址。 */
    public static List<String> localIps() {
        List<String> out = new ArrayList<>();
        try {
            Enumeration<NetworkInterface> nis = NetworkInterface.getNetworkInterfaces();
            while (nis.hasMoreElements()) {
                NetworkInterface ni = nis.nextElement();
                if (!ni.isUp() || ni.isLoopback() || ni.isVirtual()) continue;
                Enumeration<InetAddress> addrs = ni.getInetAddresses();
                while (addrs.hasMoreElements()) {
                    InetAddress a = addrs.nextElement();
                    if (a instanceof Inet4Address && !a.isLoopbackAddress()) {
                        out.add(a.getHostAddress());
                    }
                }
            }
        } catch (Exception ignored) {}
        Collections.sort(out);
        return out;
    }
}
