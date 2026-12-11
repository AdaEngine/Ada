# Studio Android Float math correction

Timeline and node zoom call `Android.powf` on Android and keep the existing Float zoom calls on other platforms. Both terrain samplers round Float interval counts upward. Heightfield sampling applies its existing cap before integer conversion and separates the Float interpolation fraction from the vector offset.

Android bq #417 supplied the pre-fix compiler diagnostics. The local Swift comparison passed for positive and negative scroll values, timeline clamps, rounding and terrain sample limits. It also checked that a quotient overflowing Float cannot bypass the 128-sample cap. Independent review confirmed the Android Float power signature and matched the original terrain rounding and caps in 2,016 cases.
