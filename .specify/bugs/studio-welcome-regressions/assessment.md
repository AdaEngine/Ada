# Studio Welcome Screen Regressions

## Report

On Windows, the user reports that the welcome panel previously used a different layout, the **Join a session** action has the wrong shape and color, and the recent-project search area lost its bulk cleanup button.

## Assessment

- Commit `b084767e` added the session panel's field-style button to the welcome header. The attached Windows screenshot shows the button using low-contrast text and a smaller corner radius than the adjacent **Sign in** control.
- The current center panel's layout is unchanged between `1927d163`, the parent of `b084767e`, the December 12 merge backup `470b4cc1`, and current main `9e8e03b7`. Local branches, stashes, reflogs and unreachable objects reviewed so far contain no later replacement. The intended earlier appearance is unresolved.
- The current registry supports removing one recent-project entry at a time. The recent-project list already has asynchronous availability inspection. Its availability flag also covers unreadable and invalid projects, so it is too broad for a command described as removing missing entries.
- No historical bulk-cleanup implementation was identified in the Git data inspected. The user's description establishes the expected command and location.

## Proposed Remediation

Use the welcome header's adjacent account button as the reference for the session action's 28 pt height, surface, foreground, and corner radius. Preserve the existing join action. Place a labeled cleanup icon immediately beside the recent-project search. Revalidate missing paths when the user confirms the action and update only the recent-project registry. Keep inaccessible locations and entries with invalid manifests in the list. Use the existing tooltip and focus patterns and a separate 44 pt hit area on applicable touch layouts.

Restore the center panel once its previous appearance can be identified from a reference.

## Verification

A temporary registry should contain an existing project, a missing project, and an existing folder with an invalid project manifest. Exercise the cleanup action and verify the resulting registry and files. Render the welcome screen in English and Russian at normal and minimum widths and exercise the join button and cleanup button using pointer and keyboard, plus the cleanup touch targets on each affected mobile layout.
