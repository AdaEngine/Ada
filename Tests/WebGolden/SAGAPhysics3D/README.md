# SAGA 3D physics smoke scene

A minimal project for the browser check of `AdaPhysics.PhysicsBody3DComponent`, the 3D body Ada Studio authors: a perspective
camera, a static green floor and a red dynamic cube that starts 5 m above it. The scene runs Box3D in the browser Player.

1. Export the web player and pack this project into it, as described in the
   [3D smoke scene README](../SAGASmoke/README.md).
2. Run `node script/web_golden_saga.mjs <bundle> --physics3d`. It waits for 300 presented frames (the cube falls in about a
   second), then requires a settled frame in which the red cube lies on the green floor: the lowest red pixel must be below
   the floor's far edge and the cube must not float. Pass `--actual=<path.png>` to save the captured frame.
3. Play and Stop repeatedly (the Studio check in the spec) to look for leaks; this smoke only covers one run.
