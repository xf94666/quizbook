package com.quizbook.doctester;

import android.app.Activity;
import android.net.Uri;
import android.os.Bundle;
import android.widget.TextView;
import android.widget.Toast;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.Date;

/**
 * 假的外部应用：模拟 WPS 那种「读入 → 改内容 → 整体写回原文件」的行为。
 * 用来在模拟器里验证 QuizBook 的 content:// 通路和「改完回 App 自动同步」。
 */
public class TestActivity extends Activity {

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        Uri uri = getIntent() == null ? null : getIntent().getData();
        String msg;
        try {
            if (uri == null) {
                msg = "没有拿到文件 URI";
            } else {
                InputStream in = getContentResolver().openInputStream(uri);
                if (in == null) throw new RuntimeException("openInputStream 返回 null");
                ByteArrayOutputStream bos = new ByteArrayOutputStream();
                byte[] buf = new byte[8192];
                int n;
                while ((n = in.read(buf)) > 0) bos.write(buf, 0, n);
                in.close();
                byte[] data = bos.toByteArray();

                // 模拟编辑器：末尾追加标记行 + 100KB 填充，让 App 里能看出大小变化
                StringBuilder sb = new StringBuilder();
                sb.append("\nEDITED-BY-TESTER ").append(new Date().toString()).append('\n');
                for (int i = 0; i < 100 * 1024; i++) sb.append('X');
                byte[] add = sb.toString().getBytes("UTF-8");
                byte[] all = new byte[data.length + add.length];
                System.arraycopy(data, 0, all, 0, data.length);
                System.arraycopy(add, 0, all, data.length, add.length);

                OutputStream out = getContentResolver().openOutputStream(uri, "wt");
                if (out == null) throw new RuntimeException("openOutputStream 返回 null");
                out.write(all);
                out.close();
                msg = "读到 " + data.length + " 字节，写回 " + all.length + " 字节\n" + uri;
            }
        } catch (Exception e) {
            msg = "失败：" + e;
        }
        TextView tv = new TextView(this);
        tv.setText(msg);
        tv.setPadding(48, 160, 48, 48);
        tv.setTextSize(18);
        setContentView(tv);
        Toast.makeText(this, msg.split("\n")[0], Toast.LENGTH_LONG).show();
    }
}
