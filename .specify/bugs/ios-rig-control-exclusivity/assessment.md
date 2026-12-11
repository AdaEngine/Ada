# iOS simulator rig-control compilation failure

- **Result**: in-contract

The Debug AdaEditor-iPhoneOS build on iOS 26.3 reaches Swift compilation and fails at SkeletalAnimationPlayer.sampleRigControls with overlapping accesses to self.rigControls. The mutating optional-chain call and its reads from the player must be separated. The contract is unchanged: sample the same values and mutate the existing controls in place, without copying and mutating their buffers.

## Proposed Remediation

Snapshot the arguments before invoking the mutating call. Only SkeletalAnimationPlayer.swift changes in production. Rebuild the same simulator target and launch with the per-process Metal HUD environment. Existing FullBodyIKControlAnimationTests cover sampling; this compiler failure is not a behavioral TDD Red.
