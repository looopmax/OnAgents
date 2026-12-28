package dev.looopmax.onagents.probe;

import android.app.Activity;
import android.os.Bundle;
import android.util.Log;
import android.widget.TextView;
import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;

public final class ProbeActivity extends Activity {
    static {
        System.loadLibrary("onagents_mobile_probe");
    }

    private static native int score(int impact, int probability);

    @Override
    public void onCreate(Bundle state) {
        super.onCreate(state);
        int passed = 0;
        for (int a = 1; a <= 5; a++) {
            for (int b = 1; b <= 5; b++) {
                if (score(a, b) == a * b) passed++;
            }
        }
        boolean rejected = score(0, 1) == -1 && score(1, 6) == -1;
        String result = "JNI + Rust + Wasm   " + passed + "/25   rejected=" + rejected;
        Log.i("OnAgentsProbe", result);
        TextView label = new TextView(this);
        label.setText(result);
        label.setGravity(android.view.Gravity.CENTER);
        setContentView(label);
        // The optional comparison build packages a CLI executable, not a JNI API.
        File bun = new File(getApplicationInfo().nativeLibraryDir, "libbun_cli.so");
        if (bun.isFile()) new Thread(() -> runBundledCheck(bun)).start();
    }

    private void runBundledCheck(File bun) {
        try {
            File dir = getFilesDir();
            for (String name : new String[] {"verify.ts", "build/rule.wasm"}) {
                File dest = new File(dir, name);
                dest.getParentFile().mkdirs();
                try (InputStream input = getAssets().open(name);
                     FileOutputStream file = new FileOutputStream(dest)) {
                    byte[] buf = new byte[4096];
                    int n;
                    while ((n = input.read(buf)) != -1) file.write(buf, 0, n);
                }
            }
            ProcessBuilder pb = new ProcessBuilder(bun.getAbsolutePath(), "verify.ts");
            pb.directory(dir).redirectErrorStream(true);
            pb.environment().put("HOME", dir.getAbsolutePath());
            pb.environment().put("TMPDIR", getCacheDir().getAbsolutePath());
            Process proc = pb.start();
            try (BufferedReader br = new BufferedReader(
                    new InputStreamReader(proc.getInputStream()))) {
                String s;
                while ((s = br.readLine()) != null) Log.i("OnAgentsProbe", "Bun: " + s);
            }
            Log.i("OnAgentsProbe", "Bun exit=" + proc.waitFor());
        } catch (Exception e) {
            Log.e("OnAgentsProbe", "Error running packaged binary", e);
        }
    }
}
