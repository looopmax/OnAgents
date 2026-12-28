package dev.looopmax.onagents.probe;

import android.app.Activity;
import android.os.Bundle;
import android.util.Log;
import android.widget.TextView;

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
    }
}
