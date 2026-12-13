package com.quizbook.local;

import org.json.JSONObject;

import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.net.NetworkInterface;
import java.net.SocketTimeoutException;
import java.util.ArrayList;
import java.util.Enumeration;
import java.util.List;

/**
 * 局域网发现（UDP 广播）。
 *
 * - 开着「允许被发现」时，占着 8738 等一句 "QB_DISCOVER_V1"，收到就回一条
 *   {"app":"quizbook","id":..,"name":..,"account":..,"port":httpPort}
 *   （不包含配对码：码只显示在本机屏幕上）
 * - 搜索一侧向 255.255.255.255 和本机 /24 广播地址各发几次，2.4 秒内收集应答。
 *
 * 和 plan 项目里的做法一致：只做"找得到"，不做自动配对；连不连由页面上的人点。
 */
public class LanDiscovery {

    public static final int PORT = 8738;
    public static final String MAGIC = "QB_DISCOVER_V1";
    public static final String APP = "quizbook";

    private DatagramSocket beacon;
    private Thread thread;
    private volatile boolean running;
    private int httpPort;
    private String extraJson = "{}";

    public synchronized boolean isRunning() {
        return running;
    }

    /** 换账户名之类的信息时调用，不用重启 socket */
    public void setExtra(String json) {
        if (json != null && json.length() > 0) extraJson = json;
    }

    public synchronized void start(int port) {
        if (running) {
            httpPort = port;
            return;
        }
        httpPort = port;
        try {
            beacon = new DatagramSocket(PORT);
            beacon.setBroadcast(true);
        } catch (Exception e) {
            beacon = null;
            return;
        }
        running = true;
        thread = new Thread(new Runnable() {
            @Override public void run() {
                byte[] buf = new byte[512];
                while (running && beacon != null && !beacon.isClosed()) {
                    try {
                        DatagramPacket p = new DatagramPacket(buf, buf.length);
                        beacon.receive(p);
                        String text = new String(p.getData(), 0, p.getLength(), "UTF-8");
                        if (!MAGIC.equals(text.trim())) continue;
                        JSONObject o = new JSONObject(extraJson);
                        JSONObject out = new JSONObject();
                        out.put("app", APP);
                        out.put("id", o.optString("id", ""));
                        out.put("name", o.optString("name", ""));
                        out.put("account", o.optString("account", ""));
                        out.put("port", httpPort);
                        byte[] bytes = out.toString().getBytes("UTF-8");
                        beacon.send(new DatagramPacket(bytes, bytes.length, p.getAddress(), p.getPort()));
                    } catch (Exception e) {
                        if (!running) break;
                    }
                }
            }
        }, "qb-beacon");
        thread.setDaemon(true);
        thread.start();
    }

    public synchronized void stop() {
        running = false;
        try {
            if (beacon != null) beacon.close();
        } catch (Exception ignored) {}
        beacon = null;
    }

    /** 搜一次，返回 JSON 数组字符串：[{name,account,id,host,port}] */
    public static String scan() {
        List<String> found = new ArrayList<String>();
        String selfIp = localIp();
        DatagramSocket sock = null;
        try {
            sock = new DatagramSocket();
            sock.setBroadcast(true);
            sock.setSoTimeout(250);
            byte[] hello = MAGIC.getBytes("UTF-8");
            InetAddress all = InetAddress.getByName("255.255.255.255");
            InetAddress subnet = subnetBroadcast(selfIp);
            for (int i = 0; i < 3; i++) {
                sock.send(new DatagramPacket(hello, hello.length, all, PORT));
                if (subnet != null) {
                    sock.send(new DatagramPacket(hello, hello.length, subnet, PORT));
                }
            }
            long end = System.currentTimeMillis() + 2400;
            byte[] buf = new byte[1024];
            while (System.currentTimeMillis() < end) {
                try {
                    DatagramPacket p = new DatagramPacket(buf, buf.length);
                    sock.receive(p);
                    String text = new String(p.getData(), 0, p.getLength(), "UTF-8");
                    JSONObject j = new JSONObject(text);
                    if (!APP.equals(j.optString("app"))) continue;
                    String host = p.getAddress().getHostAddress();
                    if (selfIp != null && selfIp.length() > 0 && selfIp.equals(host)) continue;
                    int prt = j.optInt("port", 0);
                    if (prt <= 0) continue;
                    JSONObject item = new JSONObject();
                    item.put("name", j.optString("name", ""));
                    item.put("account", j.optString("account", ""));
                    item.put("id", j.optString("id", ""));
                    item.put("host", host);
                    item.put("port", prt);
                    boolean dup = false;
                    for (String s : found) {
                        if (s.contains("\"host\":\"" + host + "\"")) { dup = true; break; }
                    }
                    if (!dup) found.add(item.toString());
                } catch (SocketTimeoutException te) {
                    // 继续等到点
                } catch (Exception ignored) {}
            }
        } catch (Exception ignored) {
        } finally {
            if (sock != null) {
                try { sock.close(); } catch (Exception ignored) {}
            }
        }
        return "[" + join(found, ",") + "]";
    }

    private static String join(List<String> list, String sep) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < list.size(); i++) {
            if (i > 0) sb.append(sep);
            sb.append(list.get(i));
        }
        return sb.toString();
    }

    /** 本机在 Wi-Fi/以太网上的 IPv4 */
    public static String localIp() {
        try {
            Enumeration<NetworkInterface> nis = NetworkInterface.getNetworkInterfaces();
            while (nis.hasMoreElements()) {
                NetworkInterface ni = nis.nextElement();
                if (!ni.isUp()) continue;
                String n = ni.getName();
                if (n == null) continue;
                if (!(n.startsWith("wlan") || n.startsWith("ap") || n.startsWith("eth"))) continue;
                Enumeration<InetAddress> as = ni.getInetAddresses();
                while (as.hasMoreElements()) {
                    InetAddress a = as.nextElement();
                    if (a instanceof java.net.Inet4Address) return a.getHostAddress();
                }
            }
        } catch (Exception ignored) {}
        return "";
    }

    private static InetAddress subnetBroadcast(String ip) {
        try {
            if (ip == null || ip.length() == 0) return null;
            String[] q = ip.split("\\.");
            if (q.length != 4) return null;
            return InetAddress.getByName(q[0] + "." + q[1] + "." + q[2] + ".255");
        } catch (Exception e) {
            return null;
        }
    }
}
