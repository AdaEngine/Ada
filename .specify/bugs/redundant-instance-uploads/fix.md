# Keep queued instance bytes stable and upload the edited span

- Track the first and last changed instance independently for each in-flight buffer. Upload that span within the active prefix. Keep a pending tail if a write was skipped, and upload all live instances when the GPU buffer grows.
- Refresh the destination frame in place. Copy immutable attributes from the previous list in draw order and fetch both transforms from the current extraction.
- On native SAGA backends, share the CPU bytes of a large unmapped buffer with the queued write. Swift array value semantics preserve the queued version if the producer edits the buffer before submission. A partial write passes the source range to the device or copies the edited span for a small batch.
- Materialize the aligned CPU pointer on first access. Keep its address stable until destruction and snapshot subsequent pointer writes on upload.

The buffer API, frame count, instance stride, shader inputs and visibility rules are unchanged. Queued and mapped data keep their existing lifetime guarantees.
