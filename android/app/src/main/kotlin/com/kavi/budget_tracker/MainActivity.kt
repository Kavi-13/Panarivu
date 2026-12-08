package com.kavi.budget_tracker

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// FlutterFragmentActivity: local_auth's fingerprint prompt needs a FragmentActivity.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "budget_tracker/upi").setMethodCallHandler { call, result ->
            when (call.method) {
                "apps" -> result.success(upiApps())
                "shareQr" -> shareQr(call.argument<String>("path"), call.argument<String>("package"), result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "budget_tracker/whatsapp").setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> result.success(openWhatsApp(call.argument<String>("phone"), call.argument<String>("text")))
                else -> result.notImplemented()
            }
        }
    }

    /** Opens the chat with [phone] (digits with country code) and [text] typed in. WhatsApp first, then Business. */
    private fun openWhatsApp(phone: String?, text: String?): Boolean {
        if (phone.isNullOrEmpty() || !phone.all { it.isDigit() }) return false
        val uri = Uri.parse("https://api.whatsapp.com/send?phone=$phone&text=" + Uri.encode(text ?: ""))
        for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
            try {
                startActivity(Intent(Intent.ACTION_VIEW, uri).setPackage(pkg))
                return true
            } catch (e: ActivityNotFoundException) {
                // not installed, try the next one
            }
        }
        return false
    }

    /**
     * UPI apps that can take a shared QR image: handlers of upi://pay that also accept
     * an image/png share (needs both <queries> entries in the manifest on Android 11+).
     */
    private fun upiApps(): List<Map<String, String>> {
        val upi = handlers(Intent(Intent.ACTION_VIEW, Uri.parse("upi://pay")))
        val images = handlers(Intent(Intent.ACTION_SEND).setType("image/png")).map { it.activityInfo.packageName }.toSet()
        return upi
            .filter { it.activityInfo.packageName in images }
            .map { mapOf("package" to it.activityInfo.packageName, "name" to it.loadLabel(packageManager).toString()) }
            .distinctBy { it["package"] }
    }

    private fun handlers(intent: Intent) = if (Build.VERSION.SDK_INT >= 33) {
        packageManager.queryIntentActivities(intent, PackageManager.ResolveInfoFlags.of(0))
    } else {
        @Suppress("DEPRECATION") packageManager.queryIntentActivities(intent, 0)
    }

    /** Shares the QR PNG at [path] (must be in cache/upi_qr/) to the UPI app [pkg], read-only. */
    private fun shareQr(path: String?, pkg: String?, result: MethodChannel.Result) {
        val dir = File(cacheDir, "upi_qr").canonicalFile
        val file = path?.let { File(it).canonicalFile }
        if (file == null || file.parentFile != dir || !file.isFile) {
            result.error("bad_file", "QR image not found", null); return
        }
        if (pkg.isNullOrEmpty()) {
            result.error("no_app", "No UPI app chosen", null); return
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.qrfiles", file)
        val intent = Intent(Intent.ACTION_SEND)
            .setType("image/png")
            .putExtra(Intent.EXTRA_STREAM, uri)
            .setPackage(pkg)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        intent.clipData = ClipData.newRawUri("Payment QR", uri)
        try {
            startActivity(intent)
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("no_app", "UPI app not found", null)
        }
    }
}
