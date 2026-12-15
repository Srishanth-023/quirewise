package com.quirewise.mobile.platform

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.graphics.pdf.PdfDocument
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.core.content.FileProvider
import com.quirewise.mobile.worker.WorkerClient
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileOutputStream
import java.security.KeyStore
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class SafBridgePlugin(
    private val activity: FlutterFragmentActivity,
    private val workerClient: WorkerClient,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "in.struzon.quirewise/platform"
        private const val REQ_PICK_DOCS = 4101
        private const val REQ_SAVE_AS = 4102
        private const val REQ_CAPTURE_PHOTO = 4103
        private const val KEY_ALIAS = "quirewise_vault_aes256_v1"
        private const val MAX_INPUT_BYTES = 2L * 1024L * 1024L * 1024L
    }

    private val ioExecutor = Executors.newCachedThreadPool()
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingSaveAsResult: MethodChannel.Result? = null
    private var pendingSaveAsSource: File? = null
    private var pendingPhotoResult: MethodChannel.Result? = null
    private var pendingPhotoFile: File? = null
    private val initialSharedPaths = mutableListOf<Map<String, Any>>()

    fun handleIncomingIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action ?: return
        if (action == Intent.ACTION_VIEW) {
            intent.data?.let { uri -> stageSingleUri(uri)?.let { initialSharedPaths.add(it) } }
        } else if (action == Intent.ACTION_SEND) {
            @Suppress("DEPRECATION")
            val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            uri?.let { stageSingleUri(it)?.let { mapped -> initialSharedPaths.add(mapped) } }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getContextPaths" -> {
                @Suppress("DEPRECATION")
                val packageInfo = activity.packageManager.getPackageInfo(activity.packageName, 0)
                result.success(
                    mapOf(
                        "versionName" to packageInfo.versionName,
                        "filesDir" to activity.filesDir.absolutePath,
                        "cacheDir" to activity.cacheDir.absolutePath,
                        "noBackupDir" to activity.noBackupFilesDir.absolutePath,
                        "nativeLibDir" to activity.applicationInfo.nativeLibraryDir,
                    )
                )
            }

            "consumeSharedInputs" -> {
                val copy = initialSharedPaths.toList()
                initialSharedPaths.clear()
                result.success(copy)
            }

            "pickDocuments" -> {
                if (pendingPickResult != null) {
                    result.error("BUSY", "A document picker is already open.", null)
                    return
                }
                val allowMultiple = call.argument<Boolean>("allowMultiple") ?: true
                val mimeTypes = call.argument<List<String>>("mimeTypes")
                    ?: listOf("application/pdf")
                pendingPickResult = result
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = if (mimeTypes.size == 1) mimeTypes.first() else "*/*"
                    putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toTypedArray())
                    putExtra(Intent.EXTRA_ALLOW_MULTIPLE, allowMultiple)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                activity.startActivityForResult(intent, REQ_PICK_DOCS)
            }

            "runWorkerQuery" -> {
                val filePath = call.argument<String>("filePath")
                val queryJson = call.argument<String>("queryJson")
                if (filePath.isNullOrBlank() || queryJson.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "filePath and queryJson are required.", null)
                    return
                }
                ioExecutor.execute {
                    val out = try {
                        workerClient.runQuery(filePath, queryJson)
                    } catch (t: Throwable) {
                        val msg = org.json.JSONObject.quote(t.message ?: "Worker query failed.")
                        """{"ok":false,"error":{"code":"QW-INTERNAL","message":$msg}}"""
                    }
                    activity.runOnUiThread { result.success(out) }
                }
            }

            "runWorkerUnit" -> {
                val unitJson = call.argument<String>("unitJson")
                val inputPaths = call.argument<List<String>>("inputPaths")
                val stageDir = call.argument<String>("stageDir")
                if (unitJson.isNullOrBlank() || inputPaths == null || stageDir.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "unitJson, inputPaths, stageDir required.", null)
                    return
                }
                ioExecutor.execute {
                    val out = try {
                        workerClient.runTool(unitJson, inputPaths, stageDir)
                    } catch (t: Throwable) {
                        val msg = org.json.JSONObject.quote(t.message ?: "Worker tool execution failed.")
                        """{"ok":false,"error":{"code":"QW-INTERNAL","message":$msg}}"""
                    }
                    activity.runOnUiThread { result.success(out) }
                }
            }

            "saveToDownloads" -> {
                val sourcePath = call.argument<String>("sourcePath")
                val displayName = call.argument<String>("displayName")
                if (sourcePath.isNullOrBlank() || displayName.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "sourcePath and displayName required.", null)
                    return
                }
                ioExecutor.execute {
                    try {
                        val savedLocation = saveFileToDownloads(File(sourcePath), displayName)
                        activity.runOnUiThread { result.success(savedLocation) }
                    } catch (t: Throwable) {
                        activity.runOnUiThread {
                            result.error("SAVE_FAILED", t.message ?: "Failed saving to Downloads.", null)
                        }
                    }
                }
            }

            "saveWithPicker" -> {
                val sourcePath = call.argument<String>("sourcePath")
                val suggestedName = call.argument<String>("suggestedName") ?: "output.pdf"
                if (sourcePath.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "sourcePath required.", null)
                    return
                }
                if (pendingSaveAsResult != null) {
                    result.error("BUSY", "Save dialog already open.", null)
                    return
                }
                val file = File(sourcePath)
                if (!file.isFile) {
                    result.error("NOT_FOUND", "Staged output file does not exist.", null)
                    return
                }
                pendingSaveAsSource = file
                pendingSaveAsResult = result
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = mimeTypeForName(suggestedName)
                    putExtra(Intent.EXTRA_TITLE, suggestedName)
                }
                activity.startActivityForResult(intent, REQ_SAVE_AS)
            }

            "shareFile" -> {
                val sourcePath = call.argument<String>("sourcePath")
                val mimeType = call.argument<String>("mimeType") ?: "application/pdf"
                if (sourcePath.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "sourcePath required.", null)
                    return
                }
                val file = File(sourcePath)
                if (!file.isFile) {
                    result.error("NOT_FOUND", "File does not exist.", null)
                    return
                }
                val uri = FileProvider.getUriForFile(
                    activity,
                    "${activity.packageName}.fileprovider",
                    file,
                )
                val shareMime = if (mimeType.isBlank()) mimeTypeForName(file.name) else mimeType
                val share = Intent(Intent.ACTION_SEND).apply {
                    type = shareMime
                    putExtra(Intent.EXTRA_STREAM, uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                activity.startActivity(Intent.createChooser(share, file.name))
                result.success(true)
            }

            "openExternal" -> {
                val sourcePath = call.argument<String>("sourcePath")
                val mimeType = call.argument<String>("mimeType") ?: ""
                if (sourcePath.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "sourcePath required.", null)
                    return
                }
                val file = File(sourcePath)
                if (!file.isFile) {
                    result.error("NOT_FOUND", "File does not exist.", null)
                    return
                }
                val uri = FileProvider.getUriForFile(
                    activity,
                    "${activity.packageName}.fileprovider",
                    file,
                )
                val resolvedMime = if (mimeType.isBlank()) mimeTypeForName(file.name) else mimeType
                val view = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, resolvedMime)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                try {
                    activity.startActivity(Intent.createChooser(view, file.name))
                    result.success(true)
                } catch (t: Throwable) {
                    result.error("OPEN_FAILED", t.message ?: "No Android viewer installed for $resolvedMime", null)
                }
            }

            "sealSecret" -> {
                val plain = call.argument<ByteArray>("plain")
                if (plain == null) {
                    result.error("INVALID_ARGS", "plain bytes required", null)
                    return
                }
                result.success(sealWithKeystore(plain))
            }

            "unsealSecret" -> {
                val sealed = call.argument<ByteArray>("sealed")
                if (sealed == null) {
                    result.error("INVALID_ARGS", "sealed bytes required", null)
                    return
                }
                result.success(unsealWithKeystore(sealed))
            }

            "capturePhoto" -> {
                if (pendingPhotoResult != null) {
                    result.error("BUSY", "Camera capture is already open.", null)
                    return
                }
                val captureDir = File(File(activity.cacheDir, "inputs"), UUID.randomUUID().toString())
                    .apply { mkdirs() }
                val destFile = File(captureDir, "scan_${System.currentTimeMillis()}.jpg")
                val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                    val uri = FileProvider.getUriForFile(
                        activity,
                        "${activity.packageName}.fileprovider",
                        destFile,
                    )
                    putExtra(MediaStore.EXTRA_OUTPUT, uri)
                    addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                }
                if (intent.resolveActivity(activity.packageManager) == null) {
                    captureDir.deleteRecursively()
                    result.error("NO_CAMERA", "No camera application available on this device.", null)
                    return
                }
                pendingPhotoFile = destFile
                pendingPhotoResult = result
                activity.startActivityForResult(intent, REQ_CAPTURE_PHOTO)
            }

            "renderHtmlToPdf" -> {
                val htmlPath = call.argument<String>("htmlPath")
                val stageDir = call.argument<String>("stageDir")
                val outputName = call.argument<String>("outputName") ?: "document.pdf"
                if (htmlPath.isNullOrBlank() || stageDir.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "htmlPath and stageDir required.", null)
                    return
                }
                renderHtmlOfflineToPdf(File(htmlPath), File(stageDir), sanitizeName(outputName), result)
            }

            "clearSandboxCache" -> {
                ioExecutor.execute {
                    val freed = clearDirs(
                        File(activity.cacheDir, "inputs"),
                        File(activity.cacheDir, "stage"),
                    )
                    activity.runOnUiThread { result.success(freed) }
                }
            }

            else -> result.notImplemented()
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == REQ_PICK_DOCS) {
            val cb = pendingPickResult ?: return false
            pendingPickResult = null
            if (resultCode != Activity.RESULT_OK || data == null) {
                cb.success(emptyList<Map<String, Any>>())
                return true
            }
            val uris = mutableListOf<Uri>()
            data.clipData?.let { clip ->
                for (i in 0 until clip.itemCount) {
                    clip.getItemAt(i).uri?.let { uris.add(it) }
                }
            } ?: data.data?.let { uris.add(it) }

            ioExecutor.execute {
                try {
                    val staged = uris.mapNotNull { stageSingleUri(it) }
                    activity.runOnUiThread { cb.success(staged) }
                } catch (t: Throwable) {
                    activity.runOnUiThread {
                        cb.error("IMPORT_FAILED", t.message ?: "Failed reading selected file.", null)
                    }
                }
            }
            return true
        }

        if (requestCode == REQ_SAVE_AS) {
            val cb = pendingSaveAsResult ?: return false
            val src = pendingSaveAsSource
            pendingSaveAsResult = null
            pendingSaveAsSource = null
            if (resultCode != Activity.RESULT_OK || data?.data == null || src == null) {
                cb.success(null)
                return true
            }
            val destUri = data.data!!
            ioExecutor.execute {
                try {
                    activity.contentResolver.openOutputStream(destUri)?.use { out ->
                        src.inputStream().use { input -> input.copyTo(out) }
                        out.flush()
                    } ?: throw IllegalStateException("Could not open selected output location.")
                    activity.runOnUiThread { cb.success(destUri.toString()) }
                } catch (t: Throwable) {
                    activity.runOnUiThread {
                        cb.error("SAVE_FAILED", t.message ?: "Failed writing to selected folder.", null)
                    }
                }
            }
            return true
        }

        if (requestCode == REQ_CAPTURE_PHOTO) {
            val cb = pendingPhotoResult ?: return false
            val photoFile = pendingPhotoFile
            pendingPhotoResult = null
            pendingPhotoFile = null
            if (resultCode != Activity.RESULT_OK || photoFile == null || !photoFile.isFile || photoFile.length() == 0L) {
                photoFile?.parentFile?.deleteRecursively()
                cb.success(null)
                return true
            }
            cb.success(
                mapOf(
                    "path" to photoFile.absolutePath,
                    "name" to photoFile.name,
                    "sizeBytes" to photoFile.length(),
                )
            )
            return true
        }

        return false
    }

    private fun stageSingleUri(uri: Uri): Map<String, Any>? {
        val rawName = queryDisplayName(uri) ?: "document.pdf"
        val cleanName = sanitizeName(rawName)
        val folder = File(File(activity.cacheDir, "inputs"), UUID.randomUUID().toString()).apply {
            mkdirs()
        }
        val dest = File(folder, cleanName)
        var total = 0L
        activity.contentResolver.openInputStream(uri)?.use { input ->
            FileOutputStream(dest).use { out ->
                val buf = ByteArray(64 * 1024)
                while (true) {
                    val n = input.read(buf)
                    if (n <= 0) break
                    total += n
                    if (total > MAX_INPUT_BYTES) {
                        out.close()
                        dest.delete()
                        throw IllegalArgumentException("Input exceeds 2 GB safety limit.")
                    }
                    out.write(buf, 0, n)
                }
                out.fd.sync()
            }
        } ?: return null
        return mapOf(
            "path" to dest.absolutePath,
            "name" to cleanName,
            "sizeBytes" to total,
        )
    }

    private fun queryDisplayName(uri: Uri): String? {
        activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) return cursor.getString(idx)
                }
            }
        return uri.lastPathSegment
    }

    private fun sanitizeName(raw: String): String {
        val base = File(raw).name.ifBlank { "document.pdf" }
        val clean = buildString {
            for (c in base) {
                append(if (c in charArrayOf('/', '\\', '\u0000', ':', '*', '?', '"', '<', '>', '|')) '_' else c)
            }
        }.trim()
        return if (clean.isEmpty() || clean == "." || clean == "..") "document.pdf" else clean
    }

    private fun mimeTypeForName(fileName: String): String {
        return when (fileName.substringAfterLast('.', "").lowercase()) {
            "pdf" -> "application/pdf"
            "png" -> "image/png"
            "jpg", "jpeg" -> "image/jpeg"
            "webp" -> "image/webp"
            "tif", "tiff" -> "image/tiff"
            "txt" -> "text/plain"
            "md", "markdown" -> "text/markdown"
            "html", "htm" -> "text/html"
            "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            "pptx" -> "application/vnd.openxmlformats-officedocument.presentationml.presentation"
            "xlsx" -> "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            "zip" -> "application/zip"
            else -> "application/octet-stream"
        }
    }

    private fun saveFileToDownloads(source: File, wantedName: String): String {
        if (!source.isFile) throw IllegalArgumentException("Output file no longer exists.")
        val safeName = sanitizeName(wantedName)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = activity.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                put(MediaStore.Downloads.MIME_TYPE, mimeTypeForName(safeName))
                put(
                    MediaStore.Downloads.RELATIVE_PATH,
                    "${Environment.DIRECTORY_DOWNLOADS}/Quirewise",
                )
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val itemUri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore refused Downloads entry.")
            try {
                resolver.openOutputStream(itemUri)?.use { out ->
                    source.inputStream().use { input -> input.copyTo(out) }
                    out.flush()
                } ?: throw IllegalStateException("Unable to write to Downloads stream.")
                val finished = ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }
                resolver.update(itemUri, finished, null, null)
                return "Downloads/Quirewise/$safeName"
            } catch (t: Throwable) {
                resolver.delete(itemUri, null, null)
                throw t
            }
        } else {
            @Suppress("DEPRECATION")
            val downloads = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            val destDir = File(downloads, "Quirewise").apply { mkdirs() }
            var dest = File(destDir, safeName)
            val dot = safeName.lastIndexOf('.')
            val stem = if (dot > 0) safeName.substring(0, dot) else safeName
            val ext = if (dot > 0) safeName.substring(dot) else ""
            var n = 2
            while (dest.exists()) {
                dest = File(destDir, "$stem ($n)$ext")
                n++
            }
            source.copyTo(dest, overwrite = false)
            return dest.absolutePath
        }
    }

    private fun getOrCreateKey(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = ks.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        gen.init(spec)
        return gen.generateKey()
    }

    private fun sealWithKeystore(plain: ByteArray): ByteArray {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
        val iv = cipher.iv
        val ciphertext = cipher.doFinal(plain)
        return byteArrayOf(iv.size.toByte()) + iv + ciphertext
    }

    private fun unsealWithKeystore(sealed: ByteArray): ByteArray {
        if (sealed.size < 2) throw IllegalArgumentException("Malformed sealed blob")
        val ivLen = sealed[0].toInt() and 0xFF
        val iv = sealed.copyOfRange(1, 1 + ivLen)
        val ciphertext = sealed.copyOfRange(1 + ivLen, sealed.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(128, iv))
        return cipher.doFinal(ciphertext)
    }

    private fun renderHtmlOfflineToPdf(
        htmlFile: File,
        stageDir: File,
        wantedName: String,
        result: MethodChannel.Result,
    ) {
        if (!htmlFile.isFile || htmlFile.length() > 16L * 1024L * 1024L) {
            result.error("INVALID_INPUT", "HTML file is missing or exceeds 16 MB limit.", null)
            return
        }
        ioExecutor.execute {
            val htmlText = try {
                htmlFile.readText(Charsets.UTF_8)
            } catch (t: Throwable) {
                activity.runOnUiThread {
                    result.error("READ_FAILED", t.message ?: "Unable to read HTML file.", null)
                }
                return@execute
            }

            activity.runOnUiThread {
                val mainHandler = Handler(Looper.getMainLooper())
                val finished = AtomicBoolean(false)
                val replied = AtomicBoolean(false)
                fun replySuccess(payload: String) {
                    if (replied.compareAndSet(false, true)) {
                        activity.runOnUiThread { result.success(payload) }
                    }
                }
                fun replyError(code: String, message: String) {
                    if (replied.compareAndSet(false, true)) {
                        activity.runOnUiThread { result.error(code, message, null) }
                    }
                }

                val rootContent = activity.findViewById<ViewGroup>(android.R.id.content)
                val offscreenHost = FrameLayout(activity).apply {
                    translationX = 100_000f
                }
                val webView = WebView(activity)
                val pageWidthPt = 595
                val pageHeightPt = 842
                val layoutW = pageWidthPt * 2
                val initialH = pageHeightPt * 2
                offscreenHost.addView(webView, FrameLayout.LayoutParams(layoutW, initialH))
                rootContent?.addView(offscreenHost, ViewGroup.LayoutParams(layoutW, initialH))

                fun cleanupWebView() {
                    try {
                        offscreenHost.removeAllViews()
                        rootContent?.removeView(offscreenHost)
                    } catch (_: Throwable) {
                    }
                    try {
                        webView.destroy()
                    } catch (_: Throwable) {
                    }
                }

                val timeoutRunnable = Runnable {
                    if (finished.compareAndSet(false, true)) {
                        cleanupWebView()
                        replyError("HTML_PDF_TIMEOUT", "Offline HTML rendering timed out.")
                    }
                }
                mainHandler.postDelayed(timeoutRunnable, 20_000L)

                webView.settings.apply {
                    javaScriptEnabled = false
                    allowFileAccess = false
                    allowContentAccess = false
                    domStorageEnabled = false
                    cacheMode = WebSettings.LOAD_NO_CACHE
                    loadsImagesAutomatically = false
                    useWideViewPort = true
                    loadWithOverviewMode = true
                }
                webView.measure(
                    View.MeasureSpec.makeMeasureSpec(layoutW, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(initialH, View.MeasureSpec.UNSPECIFIED),
                )
                webView.layout(0, 0, layoutW, initialH)

                webView.webViewClient = object : WebViewClient() {
                    override fun shouldOverrideUrlLoading(
                        view: WebView?,
                        request: WebResourceRequest?,
                    ): Boolean = true

                    override fun shouldInterceptRequest(
                        view: WebView?,
                        request: WebResourceRequest?,
                    ): WebResourceResponse? {
                        val scheme = request?.url?.scheme?.lowercase() ?: ""
                        if (scheme == "about" || scheme == "data") {
                            return null
                        }
                        return WebResourceResponse(
                            "text/plain",
                            "utf-8",
                            ByteArrayInputStream(ByteArray(0)),
                        )
                    }

                    override fun onPageFinished(view: WebView?, url: String?) {
                        if (!finished.compareAndSet(false, true)) return
                        mainHandler.removeCallbacks(timeoutRunnable)
                        mainHandler.postDelayed({
                            try {
                                @Suppress("DEPRECATION")
                                val scale = webView.scale.coerceAtLeast(1f)
                                val contentH = (webView.contentHeight * scale)
                                    .toInt()
                                    .coerceAtLeast(initialH)
                                webView.measure(
                                    View.MeasureSpec.makeMeasureSpec(layoutW, View.MeasureSpec.EXACTLY),
                                    View.MeasureSpec.makeMeasureSpec(contentH, View.MeasureSpec.EXACTLY),
                                )
                                webView.layout(0, 0, layoutW, contentH)

                                val pdf = PdfDocument()
                                val sliceHeight = initialH.coerceAtLeast(1)
                                val totalPages = ((contentH + sliceHeight - 1) / sliceHeight).coerceIn(1, 200)
                                val scaleToPt = pageWidthPt.toFloat() / layoutW.toFloat()

                                for (p in 0 until totalPages) {
                                    val info = PdfDocument.PageInfo.Builder(pageWidthPt, pageHeightPt, p + 1).create()
                                    val page = pdf.startPage(info)
                                    val canvas = page.canvas
                                    canvas.save()
                                    canvas.scale(scaleToPt, scaleToPt)
                                    canvas.translate(0f, -(p * sliceHeight).toFloat())
                                    webView.draw(canvas)
                                    canvas.restore()
                                    pdf.finishPage(page)
                                }

                                stageDir.mkdirs()
                                val outName = if (wantedName.lowercase().endsWith(".pdf")) wantedName else "$wantedName.pdf"
                                val finalOut = uniqueStageFile(stageDir, outName)
                                val tmpOut = File(stageDir, ".${UUID.randomUUID()}.htmltmp")
                                FileOutputStream(tmpOut).use { fos ->
                                    pdf.writeTo(fos)
                                    fos.fd.sync()
                                }
                                pdf.close()
                                cleanupWebView()

                                ioExecutor.execute {
                                    try {
                                        if (!tmpOut.renameTo(finalOut)) {
                                            tmpOut.copyTo(finalOut, overwrite = false)
                                            tmpOut.delete()
                                        }
                                        val inspectJson = """{"type":"inspect","path":"__FD_0__","password":null}"""
                                        val verifyRaw = workerClient.runQuery(finalOut.absolutePath, inspectJson)
                                        val obj = org.json.JSONObject(verifyRaw)
                                        if (!obj.optBoolean("ok", false)) {
                                            finalOut.delete()
                                            replyError("VERIFY_FAILED", "Generated PDF failed isolated verification.")
                                            return@execute
                                        }
                                        val pages = obj.getJSONObject("data")
                                            .optJSONObject("value")
                                            ?.optInt("page_count", totalPages)
                                            ?: totalPages
                                        val payload = org.json.JSONArray().put(
                                            org.json.JSONObject().apply {
                                                put("path", finalOut.absolutePath)
                                                put("name", finalOut.name)
                                                put("pages", pages)
                                                put("bytes", finalOut.length())
                                            }
                                        ).toString()
                                        replySuccess("""{"ok":true,"data":$payload}""")
                                    } catch (t: Throwable) {
                                        tmpOut.delete()
                                        finalOut.delete()
                                        replyError("HTML_PDF_FAILED", t.message ?: "HTML verification failed.")
                                    }
                                }
                            } catch (t: Throwable) {
                                cleanupWebView()
                                replyError("HTML_PDF_FAILED", t.message ?: "HTML rendering failed.")
                            }
                        }, 250)
                    }
                }
                webView.loadDataWithBaseURL("about:blank", htmlText, "text/html", "UTF-8", null)
            }
        }
    }

    private fun uniqueStageFile(dir: File, wanted: String): File {
        val dot = wanted.lastIndexOf('.')
        val stem = if (dot > 0) wanted.substring(0, dot) else wanted
        val ext = if (dot > 0) wanted.substring(dot) else ".pdf"
        var candidate = File(dir, "$stem$ext")
        var n = 2
        while (candidate.exists()) {
            candidate = File(dir, "$stem ($n)$ext")
            n++
        }
        return candidate
    }

    private fun clearDirs(vararg dirs: File): Long {
        var bytes = 0L
        for (dir in dirs) {
            if (!dir.exists()) continue
            dir.walkBottomUp().forEach { f ->
                if (f != dir) {
                    if (f.isFile) bytes += f.length()
                    f.delete()
                }
            }
        }
        return bytes
    }
}
