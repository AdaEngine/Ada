# Repository Workspace Data

- **Repository reference**: validated GitHub owner and repository, requested branch and project-relative folder. Encoded in the Playground fragment for share links.
- **Repository revision**: normalized provider identity, GitHub repository ID, resolved branch name and immutable commit SHA with project bytes and portable metadata.
- **Branch draft**: browser-only key for user, repository ID, branch and folder. Stores the base SHA, generation token and portable project state. Conflicting writes get a separate recovery record.
- **Reviewed change**: project-relative path plus its addition, replacement or deletion. Joining the validated project folder produces the repository-relative path.
- **Publication**: confirmed GitHub commit SHA or PR head, base, number and URL. Only use provider results validated against the repository and current operation.
