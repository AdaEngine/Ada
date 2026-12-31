# Mirror a complete AdaScript print call to the runtime log

- **Result**: in-contract

The existing standard library regression on main expects one log entry for a two-part print and one bounded UTF-8 entry for text crossing the 4 KiB boundary. The free function currently calls System.put once for each argument and calls System.print with no arguments. The VM's native logger receives separate pieces. On Windows the observed entries are "AdaScript", " standard library", the long prefix and a separate "z". The console line is correct but the mirrored record and its byte budget are wrong.

Send a single argument through the native print function so its normal output and length checks cover the whole message. Preserve empty prints, put, community restrictions and the conversion of non-string values. Keep the existing standard library test and verify the community prelude, including logging restrictions. No change to public scripting APIs or VM callbacks.
