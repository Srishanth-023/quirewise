package com.quirewise.mobile.worker;

import android.os.ParcelFileDescriptor;
import com.quirewise.mobile.worker.IPdfWorkerHost;

interface IPdfWorkerService {
    String pingWorker(String nativeLibDir);
    void runQueryFd(
        String queryJson,
        in ParcelFileDescriptor inputFd,
        String inputName,
        in ParcelFileDescriptor resultFd
    );
    String runUnitFds(
        String unitJson,
        in ParcelFileDescriptor[] inputFds,
        in String[] inputNames,
        IPdfWorkerHost host
    );
}
