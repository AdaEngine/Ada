# Search data model

- **PublicListing.visibility** follows the current published and unblocked authoritative record. Removal cascades to derived search state.
- **PublicListing.packageIdentity** is the immutable Store-owned archived object identity. Trusted compatibility claims bind to it.
- **SearchDocument.searchRevision** changes on updates that affect search input or on reinsertion. Reviews and download increments do not invalidate embeddings. Derive lexical and exact-token documents from bounded public fields.
- **SearchDocument.metadata** carries bounded normalized roles, styles, formats and contents. Publisher declarations remain distinguishable from inferred hints. Missing values fail strict matching.
- **CompatibilityEvidence.target** contains an exact version/platform/importer target and is unique per listing package and target. **CompatibilityEvidence.verdict** can be positive or incompatible with trusted source and verification date. Missing or unmatched evidence yields unknown.
- **EmbeddingWork.key** is a listing, search revision and model revision triple. Retry state is durable and bounded. Complete work conditionally on current eligibility and revision.
- **EmbeddingModel.activeRevision** controls semantic reads. Candidate revisions backfill without participating in queries until promotion.
- **RoleSearch.filters** are applied before eligibility and **RoleSearch.semanticParticipation** describes the mode that actually ran.