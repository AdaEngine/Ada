# Windows Studio crashes during project opening

- **Result**: in-contract

A project window must survive both native events and the first background frame deadline.
The two reported Windows dumps of ViewportFinal (69308 and 71252) contain the same 0xc000001d
trap in dispatch_assert_queue. The symbolized caller at AdaEditor.exe + 0x3bccad2 is the first
closure in WindowsApplication.run. Its DispatchSource timer targets a global queue but inherits
the enclosing main actor isolation. The test viewport did not exercise this native run loop.

Reproduce with the staged debug application opening the reported project. Limit the callback
to a sendable continuation and keep window access on the main actor. Verify the real window
survives the frame deadlines and responds to close. Preserve frame pacing and event wakeups.
