-keepattributes *Annotation*
-keep class com.quirewise.mobile.MainActivity { *; }
-keep class com.quirewise.mobile.worker.** { *; }
-keepclassmembers class com.quirewise.mobile.worker.PdfWorkerService$* { *; }
-keep class com.quirewise.mobile.platform.** { *; }
-keep class com.sun.jna.** { *; }
-keep class * implements com.sun.jna.** { *; }
-keepclassmembers class * {
    @androidx.annotation.Keep <methods>;
}
-keepclasseswithmembers class * {
    native <methods>;
}
# ML Kit discovers these registrars from manifest metadata and calls their no-arg constructors.
-keep class com.google.mlkit.** implements com.google.firebase.components.ComponentRegistrar {
    <init>();
}
-dontwarn com.sun.jna.**
-dontwarn java.awt.**
