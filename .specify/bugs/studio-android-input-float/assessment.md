# Ada Studio Android Float math in editor input

- **Result**: in-contract

Android bq #417 rejected the Float arguments to the exponentiation used for timeline and node zoom and the rounding functions used in terrain resampling. Use the Android Float power function and keep the existing power base. Round the already Float terrain intervals toward positive infinity with Swift's typed operation and split the interpolation expression into Float and vector steps. Preserve zoom bounds and terrain sample limits. Validate in the Android build and inspect the resulting APK if produced.
