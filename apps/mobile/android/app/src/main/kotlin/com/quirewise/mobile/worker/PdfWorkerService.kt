package com.quirewise.mobile.worker

import android.app.Service
import android.content.Intent
import android.os.IBinder
import android.os.ParcelFileDescriptor
import androidx.annotation.Keep
import java.io.IOException
import kotlin.concurrent.thread

class PdfWorkerService : Service() {

    @Volatile
    private var initialized = false

    @Keep
    private class OutputAllocator(
        private val host: IPdfWorkerHost,
        private val trackedFds: MutableList<ParcelFileDescriptor>,
    ) {
        @Keep
        @Suppress("unused")
        fun openOutputFd(fileName: String): Int {
            val pfd = host.openOutputSlot(fileName) ?: return -1
            trackedFds.add(pfd)
            return pfd.fd
        }

        @Keep
        @Suppress("unused")
        fun recognizePng(pngBytes: ByteArray): String {
            return runCatching {
                val (readEnd, writeEnd) = ParcelFileDescriptor.createPipe()
                readEnd.use {
                    try {
                        // Binder carries the descriptor. The rendered page can exceed its buffer.
                        thread(name = "quirewise-ocr-pipe") {
                            try {
                                ParcelFileDescriptor.AutoCloseOutputStream(writeEnd).use { output ->
                                    output.write(pngBytes)
                                }
                            } catch (_: IOException) {
                                // The reader can close early if decoding or the host fails.
                            }
                        }
                    } catch (e: RuntimeException) {
                        writeEnd.close()
                        throw e
                    }
                    host.recognizePng(readEnd)
                }
            }.getOrNull() ?: """{"ok":false,"error":"Could not send the rendered page to Android OCR."}"""
        }
    }

    @Synchronized
    private fun ensureInitialized(nativeLibDir: String?): String? {
        if (initialized) return null
        val dir = nativeLibDir?.takeIf { it.isNotBlank() } ?: applicationInfo.nativeLibraryDir
        val res = PdfWorkerNative.nativeInit(dir)
        return if (res.contains("\"ok\":true")) {
            initialized = true
            null
        } else {
            res
        }
    }

    private val binder = object : IPdfWorkerService.Stub() {
        override fun pingWorker(nativeLibDir: String?): String {
            return ensureInitialized(nativeLibDir) ?: """{"ok":true,"data":true}"""
        }

        override fun runQueryFd(
            queryJson: String,
            inputFd: ParcelFileDescriptor?,
            inputName: String?,
            resultFd: ParcelFileDescriptor?,
        ) {
            inputFd.use { input ->
                val target = requireNotNull(resultFd)
                ParcelFileDescriptor.AutoCloseOutputStream(target).bufferedWriter().use { output ->
                    val response = if (input == null) {
                        """{"ok":false,"error":{"code":"QW-PATH-DENIED","message":"Missing input descriptor."}}"""
                    } else {
                        ensureInitialized(null) ?: PdfWorkerNative.nativeRunQueryFd(
                            queryJson,
                            input.fd,
                            inputName ?: "document.pdf",
                        )
                    }
                    output.write(response)
                }
            }
        }

        override fun runUnitFds(
            unitJson: String,
            inputFds: Array<ParcelFileDescriptor>?,
            inputNames: Array<String>?,
            host: IPdfWorkerHost?,
        ): String {
            if (inputFds == null || inputNames == null || host == null) {
                return """{"ok":false,"error":{"code":"QW-INTERNAL","message":"Invalid worker arguments."}}"""
            }
            val outputTracked = mutableListOf<ParcelFileDescriptor>()
            return try {
                val initErr = ensureInitialized(null)
                if (initErr != null) {
                    initErr
                } else {
                    val rawFds = IntArray(inputFds.size) { i -> inputFds[i].fd }
                    val allocator = OutputAllocator(host, outputTracked)
                    PdfWorkerNative.nativeRunUnitFds(unitJson, rawFds, inputNames, allocator)
                }
            } finally {
                for (pfd in inputFds) {
                    runCatching { pfd.close() }
                }
                for (pfd in outputTracked) {
                    runCatching { pfd.close() }
                }
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder = binder
}
