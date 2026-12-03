package com.quirewise.mobile

import android.content.Intent
import com.quirewise.mobile.platform.SafBridgePlugin
import com.quirewise.mobile.worker.WorkerClient
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var bridgePlugin: SafBridgePlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val worker = WorkerClient(applicationContext)
        val plugin = SafBridgePlugin(this, worker)
        plugin.handleIncomingIntent(intent)
        bridgePlugin = plugin
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SafBridgePlugin.CHANNEL)
            .setMethodCallHandler(plugin)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        bridgePlugin?.handleIncomingIntent(intent)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (bridgePlugin?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }
}
