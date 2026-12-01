# Data Model — Numeric Gesture State

A press starts pending with the input device, original position, and latest applied horizontal position. A horizontal drag may own window-local relative capture. While it owns capture, only relative changed samples advance the value. A vertical gesture continues through the existing scroll path.

Releasing the button commits once. Escape, invalidation, focus loss, and ownership loss clear the press and cancel the preview. Teardown can be called repeatedly, with the original owner released at most once.
