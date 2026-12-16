package com.quirewise.mobile.worker

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.graphics.BitmapFactory
import android.os.DeadObjectException
import android.os.IBinder
import android.os.ParcelFileDescriptor
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ExecutionException
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

class WorkerClient(private val context: Context) {

    private companion object {
        const val MAX_QUERY_RESPONSE_BYTES = 32L * 1024L * 1024L
    }

    private val lock = Any()
    @Volatile
    private var service: IPdfWorkerService? = null
    @Volatile
    private var pendingBind: CompletableFuture<IPdfWorkerService>? = null

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            val stub = IPdfWorkerService.Stub.asInterface(binder)
            synchronized(lock) {
                service = stub
                pendingBind?.complete(stub)
                pendingBind = null
            }
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            synchronized(lock) {
                service = null
            }
        }

        override fun onBindingDied(name: ComponentName?) {
            synchronized(lock) {
                service = null
                pendingBind?.completeExceptionally(IllegalStateException("Isolated worker died"))
                pendingBind = null
                runCatching { context.unbindService(this) }
            }
        }
    }

    private fun getOrBindService(): IPdfWorkerService {
        var existing: IPdfWorkerService? = null
        var futureToWait: CompletableFuture<IPdfWorkerService>? = null

        synchronized(lock) {
            val current = service
            if (current != null && current.asBinder().pingBinder()) {
                existing = current
            } else {
                val f = pendingBind ?: CompletableFuture<IPdfWorkerService>().also { created ->
                    pendingBind = created
                    val intent = Intent(context, PdfWorkerService::class.java)
                    val ok = context.bindService(intent, connection, Context.BIND_AUTO_CREATE)
                    if (!ok) {
                        pendingBind = null
                        created.completeExceptionally(
                            IllegalStateException("Unable to bind PdfWorkerService")
                        )
                    }
                }
                futureToWait = f
            }
        }

        val resolved = existing ?: try {
            futureToWait!!.get(15, TimeUnit.SECONDS)
        } catch (t: Throwable) {
            synchronized(lock) {
                if (pendingBind === futureToWait) {
                    pendingBind = null
                }
            }
            throw t
        }
        val initResp = resolved.pingWorker(context.applicationInfo.nativeLibraryDir)
        val obj = JSONObject(initResp)
        if (!obj.optBoolean("ok", false)) {
            throw IllegalStateException(
                obj.optJSONObject("error")?.optString("message")
                    ?: "Worker initialization failed"
            )
        }
        return resolved
    }

    private fun <T> withRetry(block: (IPdfWorkerService) -> T): T {
        return try {
            block(getOrBindService())
        } catch (_: DeadObjectException) {
            synchronized(lock) {
                service = null
            }
            block(getOrBindService())
        }
    }

    fun runQuery(filePath: String, queryJson: String): String {
        val file = File(filePath)
        if (!file.isFile) {
            return """{"ok":false,"error":{"code":"QW-PATH-DENIED","message":"Input file not found."}}"""
        }
        // A detailed preview can exceed Binder's transaction buffer.
        val result = File.createTempFile("query-", ".json", context.cacheDir)
        try {
            withRetry { svc ->
                ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { input ->
                    val flags = ParcelFileDescriptor.MODE_WRITE_ONLY or ParcelFileDescriptor.MODE_TRUNCATE
                    ParcelFileDescriptor.open(result, flags).use { output ->
                        svc.runQueryFd(queryJson, input, file.name, output)
                    }
                }
            }
            if (result.length() > MAX_QUERY_RESPONSE_BYTES) {
                return """{"ok":false,"error":{"code":"QW-PDF-LIMIT-EXCEEDED","message":"Worker response is too large."}}"""
            }
            return result.readText()
        } finally {
            result.delete()
        }
    }

    fun runTool(unitJson: String, inputPaths: List<String>, stageDirPath: String): String {
        val stageDir = File(stageDirPath).apply { mkdirs() }
        val openInputs = mutableListOf<ParcelFileDescriptor>()
        val allocatedSlots = mutableListOf<Pair<File, String>>()

        try {
            for (p in inputPaths) {
                val f = File(p)
                if (!f.isFile) {
                    return """{"ok":false,"error":{"code":"QW-PATH-DENIED","message":"Input file not found: ${f.name}"}}"""
                }
                openInputs.add(ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY))
            }
            val names = Array(inputPaths.size) { idx -> File(inputPaths[idx]).name }

            val host = object : IPdfWorkerHost.Stub() {
                override fun openOutputSlot(fileName: String?): ParcelFileDescriptor {
                    val safeName = sanitizeOutputFileName(fileName ?: "output.pdf")
                    val tempFile = File(stageDir, ".${UUID.randomUUID()}.qwtmp")
                    val pfd = ParcelFileDescriptor.open(
                        tempFile,
                        ParcelFileDescriptor.MODE_CREATE or
                            ParcelFileDescriptor.MODE_READ_WRITE or
                            ParcelFileDescriptor.MODE_TRUNCATE,
                    )
                    synchronized(allocatedSlots) {
                        allocatedSlots.add(tempFile to safeName)
                    }
                    return pfd
                }

                override fun recognizePng(png: ParcelFileDescriptor?): String {
                    if (png == null) return ocrFailure("Missing rendered page.")
                    val bitmap = try {
                        ParcelFileDescriptor.AutoCloseInputStream(png).use(BitmapFactory::decodeStream)
                    } catch (_: Exception) {
                        null
                    } ?: return ocrFailure("Could not decode the rendered page.")

                    val recognizer = try {
                        TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                    } catch (e: Exception) {
                        bitmap.recycle()
                        return ocrFailure(e.message ?: "Could not start Android OCR.")
                    }
                    val task = try {
                        recognizer.process(InputImage.fromBitmap(bitmap, 0))
                    } catch (e: Exception) {
                        recognizer.close()
                        bitmap.recycle()
                        return ocrFailure(e.message ?: "Could not start Android OCR.")
                    }
                    // Inference can still be reading the bitmap after a timeout.
                    task.addOnCompleteListener({ completion -> completion.run() }) {
                        try {
                            recognizer.close()
                        } finally {
                            bitmap.recycle()
                        }
                    }
                    val visionText = try {
                        Tasks.await(task, 60, TimeUnit.SECONDS)
                    } catch (_: TimeoutException) {
                        return ocrFailure("Android OCR timed out while reading the page.")
                    } catch (e: ExecutionException) {
                        return ocrFailure(e.cause?.message ?: "Android OCR failed.")
                    } catch (_: InterruptedException) {
                        Thread.currentThread().interrupt()
                        return ocrFailure("Android OCR was interrupted.")
                    }

                    val words = JSONArray()
                    for (block in visionText.textBlocks) {
                        for (line in block.lines) {
                            for (elem in line.elements) {
                                val box = elem.boundingBox ?: continue
                                words.put(
                                    JSONObject()
                                        .put("text", elem.text)
                                        .put("x", box.left)
                                        .put("y", box.top)
                                        .put("w", box.width().coerceAtLeast(1))
                                        .put("h", box.height().coerceAtLeast(1))
                                )
                            }
                        }
                    }
                    return JSONObject()
                        .put("ok", true)
                        .put("text", visionText.text)
                        .put("words", words)
                        .toString()
                }
            }

            val rawResp = withRetry { svc ->
                svc.runUnitFds(unitJson, openInputs.toTypedArray(), names, host)
            }
            val parsed = JSONObject(rawResp)
            if (!parsed.optBoolean("ok", false)) {
                cleanupTemps(allocatedSlots)
                return rawResp
            }

            val items = parsed.getJSONArray("data")
            val finalArray = JSONArray()
            if (items.length() != allocatedSlots.size) {
                cleanupTemps(allocatedSlots)
                return """{"ok":false,"error":{"code":"QW-OUTPUT-VERIFY-FAILED","message":"Output count mismatch from isolated worker."}}"""
            }

            for (i in 0 until items.length()) {
                val item = items.getJSONObject(i)
                val (tmpFile, wantedName) = allocatedSlots[i]
                val finalFile = uniqueDestFile(stageDir, wantedName)
                if (!tmpFile.renameTo(finalFile)) {
                    tmpFile.copyTo(finalFile, overwrite = false)
                    tmpFile.delete()
                }
                finalArray.put(
                    JSONObject().apply {
                        put("path", finalFile.absolutePath)
                        put("name", finalFile.name)
                        if (!item.isNull("pages")) put("pages", item.getInt("pages"))
                        put("bytes", finalFile.length())
                    }
                )
            }

            return JSONObject().apply {
                put("ok", true)
                put("data", finalArray)
            }.toString()
        } catch (t: Throwable) {
            cleanupTemps(allocatedSlots)
            return JSONObject().apply {
                put("ok", false)
                put(
                    "error",
                    JSONObject().apply {
                        put("code", "QW-INTERNAL")
                        put("message", t.message ?: "Isolated worker failure")
                    }
                )
            }.toString()
        } finally {
            for (pfd in openInputs) {
                runCatching { pfd.close() }
            }
        }
    }

    private fun ocrFailure(message: String): String =
        JSONObject().put("ok", false).put("error", message).toString()

    private fun cleanupTemps(slots: List<Pair<File, String>>) {
        for ((f, _) in slots) {
            runCatching { f.delete() }
        }
    }

    private fun sanitizeOutputFileName(raw: String): String {
        val base = File(raw).name.ifBlank { "output.pdf" }
        val clean = buildString {
            for (c in base) {
                append(if (c in charArrayOf('/', '\\', '\u0000', ':', '*', '?', '"', '<', '>', '|')) '_' else c)
            }
        }.trim()
        return if (clean.isEmpty() || clean == "." || clean == "..") "output.pdf" else clean
    }

    private fun uniqueDestFile(dir: File, wanted: String): File {
        val dot = wanted.lastIndexOf('.')
        val stem = if (dot > 0) wanted.substring(0, dot) else wanted
        val ext = if (dot > 0) wanted.substring(dot) else ""
        var candidate = File(dir, "$stem$ext")
        var n = 2
        while (candidate.exists()) {
            candidate = File(dir, "$stem ($n)$ext")
            n++
        }
        return candidate
    }
}
