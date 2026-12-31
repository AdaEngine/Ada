# Preserve one host message per call

The standard library joins the arguments with Gravity's List.join and calls
System.print or System.put once. The native implementation still determines
newline handling and truncates only the mirrored text to a valid UTF-8 prefix.
The Community variant removes both calls before compiling the restricted prelude.

The regression test also checks mixed values, empty calls, the extra argument
after a truncated scalar and removal of both output calls from Community.
