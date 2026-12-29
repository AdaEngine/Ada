# Analysis: Project Dependencies in the File Tree

- **Result**: ready

T001 and T002 cover both user journeys through startup and explicit refresh, including lock validation, stable identity, authored-file isolation and read-only access. T003 covers localization, recovery and desktop interactions. T004 covers user guide navigation and the real source layout. T005 covers runtime evidence and independent review.

The design uses the existing lock and thumbnail-free file rows. A separate tree projection keeps library rows out of search, asset discovery, SwiftPM targets and mobile file consumers. The dependency manager remains the owner of installation and restoration. Review checks that file commands cannot act on a virtual row and that tabs never retain obsolete installed content.
