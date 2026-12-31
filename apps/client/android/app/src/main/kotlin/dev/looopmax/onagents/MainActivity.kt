package dev.looopmax.onagents

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var harness: HarnessChannel? = null
    private var auth: GithubChannel? = null
    private var updates: UpdateChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val app = applicationContext
        harness = HarnessChannel(flutterEngine.dartExecutor.binaryMessenger) { HarnessBinding(app) }
        auth = GithubChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        auth?.receive(intent)
        updates = UpdateChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        auth?.receive(intent)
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
        auth?.detach()
        auth = null
        harness?.detach()
        harness = null
        updates?.detach()
        updates = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
