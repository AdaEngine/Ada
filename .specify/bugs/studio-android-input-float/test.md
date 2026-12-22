# Studio Android input Float verification

- **Result**: verified

Android bq #419 compiled all four corrected files and linked `libAdaStudioMobile.so`. Initial APK packaging stopped on an obsolete `JAVA_HOME` path. Bq #423 used the staged Swift product with JDK 17 and successfully generated and aligned the unsigned APK. After the external-disk signing stage slowed down, the aligned archive was copied to the internal SSD and compared byte for byte with the original. Bq #426 signed the verified copy and passed the package checks.

The output is `/private/tmp/ada-studio-apk-419.CG0bJE/AdaStudioMobile-debug.apk`. Verification confirmed ZIP integrity, APK Signature Scheme v3, 16 KiB alignment, the arm64 native library, package ID `org.adaengine.studio`, and the Android ChatGPT return-link manifest entries. The APK was verified as a file.

The local Float probe passed the zoom, rounding and sample-cap checks. Independent review confirmed the final capped conversion on 49 boundary and extreme cases.
