package com.quirewise.mobile.worker;

import android.os.ParcelFileDescriptor;

interface IPdfWorkerHost {
    ParcelFileDescriptor openOutputSlot(String fileName);
    String recognizePng(in ParcelFileDescriptor png);
}
