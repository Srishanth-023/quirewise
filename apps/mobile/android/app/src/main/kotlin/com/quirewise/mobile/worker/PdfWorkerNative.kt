package com.quirewise.mobile.worker

internal object PdfWorkerNative {
    init {
        System.loadLibrary("quirewise_mobile_bridge")
    }

    @JvmStatic
    external fun nativeInit(nativeLibDir: String): String

    @JvmStatic
    external fun nativeRunQueryFd(queryJson: String, inputFd: Int, inputName: String): String

    @JvmStatic
    external fun nativeRunUnitFds(
        unitJson: String,
        inputFds: IntArray,
        inputNames: Array<String>,
        outputAllocator: Any,
    ): String
}
