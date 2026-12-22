# Fix — Linux playtest resident memory

Read the second `/proc/self/statm` field and convert its text explicitly to
`UInt64`. The process metrics keep the existing page-size conversion and
missing-data behavior. The repair stays in the Linux branch of the reader.
