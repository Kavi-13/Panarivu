package com.kavi.budget_tracker

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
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
                "galleryQr" -> galleryQr(call.argument<String>("path"), call.argument<String>("package"), result)
                "deleteGallery" -> result.success(deleteGallery(call.argument<String>("uri")))
                "sweepGallery" -> result.success(sweepGallery(call.argument<Number>("olderThanMs")?.toLong() ?: GALLERY_TTL_MS))
                "preferred" -> result.success(upiPrefs().getString("preferred", null))
                "setPreferred" -> {
                    upiPrefs().edit().putString("preferred", call.argument<String>("package")).apply()
                    result.success(null)
                }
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
     * Every UPI app (handlers of upi://pay), each marked whether it takes a shared QR
     * image (image/png SEND). Apps that don't get the gallery route instead.
     */
    private fun upiApps(): List<Map<String, Any>> {
        val upi = handlers(Intent(Intent.ACTION_VIEW, Uri.parse("upi://pay")))
        val images = handlers(Intent(Intent.ACTION_SEND).setType("image/png")).map { it.activityInfo.packageName }.toSet()
        // The gallery route (for apps that don't take a shared image) saves via
        // MediaStore, which needs Android 10+. Below that, only image-taking apps work.
        val found = upi
            .distinctBy { it.activityInfo.packageName }
            .filter { Build.VERSION.SDK_INT >= 29 || it.activityInfo.packageName in images }
            .map {
                val pkg = it.activityInfo.packageName
                mapOf<String, Any>("package" to pkg, "name" to it.loadLabel(packageManager).toString(), "takesImage" to (pkg in images))
            }
        // Some UPI apps (newer Paytm, PhonePe) don't answer the upi://pay query on every phone.
        // Add the installed ones from a known list (declared in <queries>) so they can be picked.
        val seen = found.map { it["package"] as String }.toSet()
        val extra = KNOWN_UPI_APPS
            .filter { it !in seen && (Build.VERSION.SDK_INT >= 29 || it in images) }
            .mapNotNull { pkg ->
                if (packageManager.getLaunchIntentForPackage(pkg) == null) return@mapNotNull null
                val label = try {
                    packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString()
                } catch (e: PackageManager.NameNotFoundException) {
                    return@mapNotNull null
                }
                mapOf<String, Any>("package" to pkg, "name" to label, "takesImage" to (pkg in images))
            }
        return found + extra
    }

    private fun upiPrefs() = getSharedPreferences("panarivu_upi", MODE_PRIVATE)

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

    /**
     * For a UPI app that refuses shared images: copies the QR into Pictures/Panarivu
     * (Android 10+, no storage permission needed for the app's own pictures) and opens
     * the app, where the user scans it from the gallery. Replies with the picture's uri,
     * which is deleted once the payment is answered (or by [sweepGallery]).
     */
    private fun galleryQr(path: String?, pkg: String?, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 29) {
            result.error("old_android", "This app needs Android 10 or newer to pay from the gallery", null); return
        }
        val dir = File(cacheDir, "upi_qr").canonicalFile
        val file = path?.let { File(it).canonicalFile }
        if (file == null || file.parentFile != dir || !file.isFile) {
            result.error("bad_file", "QR image not found", null); return
        }
        val launch = pkg?.let { packageManager.getLaunchIntentForPackage(it) }
        if (launch == null) {
            result.error("no_app", "UPI app not found", null); return
        }
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "panarivu_pay_${System.currentTimeMillis()}.png")
            put(MediaStore.Images.Media.MIME_TYPE, "image/png")
            put(MediaStore.Images.Media.RELATIVE_PATH, GALLERY_DIR)
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
        if (uri == null) {
            result.error("gallery", "Could not save the QR to the gallery", null); return
        }
        try {
            contentResolver.openOutputStream(uri)!!.use { out -> file.inputStream().use { it.copyTo(out) } }
            contentResolver.update(uri, ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }, null, null)
            startActivity(launch)
            result.success(uri.toString())
        } catch (e: Exception) {
            contentResolver.delete(uri, null, null)
            result.error("gallery", e.message ?: "Could not open the UPI app", null)
        }
    }

    /** Deletes a picture [galleryQr] saved. Only this app's own pictures can be deleted. */
    private fun deleteGallery(uri: String?): Boolean {
        if (uri == null || !uri.startsWith(MediaStore.Images.Media.EXTERNAL_CONTENT_URI.toString())) return false
        return try {
            contentResolver.delete(Uri.parse(uri), null, null) > 0
        } catch (e: Exception) {
            false
        }
    }

    /** Deletes QR pictures in Pictures/Panarivu older than [olderThanMs]; returns how many. */
    private fun sweepGallery(olderThanMs: Long): Int {
        if (Build.VERSION.SDK_INT < 29) return 0
        val cutoffSec = (System.currentTimeMillis() - olderThanMs) / 1000
        return try {
            contentResolver.delete(
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                "${MediaStore.Images.Media.RELATIVE_PATH} = ? AND ${MediaStore.Images.Media.DISPLAY_NAME} LIKE ? AND ${MediaStore.Images.Media.DATE_ADDED} < ?",
                arrayOf(GALLERY_DIR, "panarivu_pay_%", cutoffSec.toString()),
            )
        } catch (e: Exception) {
            0
        }
    }

    private companion object {
        /** UPI apps looked up by package when they don't answer the upi://pay query. Keep in step with <queries>. */
        val KNOWN_UPI_APPS = listOf(
            "net.one97.paytm", "com.phonepe.app", "com.google.android.apps.nbu.paisa.user",
            "in.org.npci.upiapp", "com.dreamplug.androidapp", "in.amazon.mShop.android.shopping",
            "com.mobikwik_new", "com.freecharge.android", "com.naviapp", "money.jupiter",
        )
        const val GALLERY_DIR = "Pictures/Panarivu/"
        const val GALLERY_TTL_MS = 10 * 60 * 1000L
    }
}
