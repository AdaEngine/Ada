# Storm Pass projects the roof beacon behind the camera

- **Result**: in-contract

The user supplied a free-flight capture looking down the route from the front left wheel. A large amber halo lies over the grass opposite the roof lamp. The contract in 052 shares the live scene with the film. A hidden lamp must not reappear across the scene.

The showcase disables engine bloom. In StormShader.swift the length of the cross product gives distance to an infinite line, so the reversed lamp direction also has zero radius. The depth test alone lets that opposite lobe through. The shader also leaves body pitch and roll out of the emitter position. Reproduce in a native flight frame facing directly away from the beacon near the left front wheel, with a second view towards it. Use the same body transform for the mesh and the lamp. Require positive camera depth beyond the near clip and a forward ray before adding the glow. Retain the depth fade and the real lamp. No change to global bloom, flight controls or the artistic contract.
