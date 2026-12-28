package dev.looopmax.onagents

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var harness: HarnessChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val app = applicationContext
        harness = HarnessChannel(flutterEngine.dartExecutor.binaryMessenger) { HarnessBinding(app) }
    }

    override fun onStart() {
        // Bind before Flutter delivers its foreground notification.
        harness?.enter()
        super.onStart()
    }

    override fun onStop() {
        harness?.leave()
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        harness?.detach()
        harness = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
