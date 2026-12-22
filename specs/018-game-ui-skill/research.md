# Research

## Skill packaging

- **Decision**: three skills (`ada-game-ui`, `ada-game-ui-hud`, `ada-game-ui-recipes`).
- **Why**: `EditorAgentKnowledge` returns only the `SKILL.md` text. A `references/` folder would be
  invisible to the in-Studio agent. The genre library already splits shared material into sibling skills.
- **Rejected**: one large skill (every task would load all recipes and the genre map).

## Values bound from scripts

- **Fact**: `UISceneInstance` resolves bindings for view and modifier arguments, so `frame` width,
  `relativePosition`, `opacity` and `If` conditions can follow script fields.
- **Fact**: `relativePosition` rejects values outside 0...1, so recipes clamp.
- **Open, settled by test**: whether AdaScript can export a list of objects usable by `ForEach`.
  Fallback: a fixed number of marker fields.

## Button feedback

- **Fact**: `.ui` buttons expose `pointerEnter` and `pointerLeave`; `textureButtonStyle` takes normal,
  highlighted, pressed and disabled images with cap insets.
- **Interpretation of FR-014**: the style shows one image for both hover and keyboard focus. Both states
  therefore have a distinct appearance from normal, shared between them.
- **Decision**: a UI action raises a cue; one audio system plays the matching `AudioSource` entity, as the
  bundled example does for gameplay sounds. Proven by a world-level test.

## Text and motion

- **Fact**: the `.ui` catalog has `fontSize` but no font family, and no animation or transition modifier.
- **Decision**: motion comes from script-driven values (size, offset, opacity). Font choice is listed as
  unavailable.

## HUD capture

- **Unverified**: `editor.play.capture` returns the game view's frame, and the visual verification skill
  says to use it for HUD checks. Confirm during the baseline that the overlay is in the image.

## Genre library transfer

- **Fact**: `f0a4b71c` applies to `main` (`88f2b8f9`) without conflicts.
- **Fact**: it adds `AgentSkills/NOTICE.md`. The existing test `skillsAreConsistent` treats every entry in
  that folder as a skill directory and would fail. It must skip files.
- **Fact**: the other two commits on the branch are DLSS work and test localization pinning. Neither is
  needed unless the library's tests fail without the pinning.

## Third-party skills

- Not adopted. Their contents and licenses could not be read from this machine.
