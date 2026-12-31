# The renderer validation package builds the baker outside its owning package

- **Result**: in-contract

The Shader Graph Apple validation job compiles a private copy of the complete command-line baker inside its test package. The tool reads package-scoped members and initializers of the rendering modules. The copy cannot compile across that boundary. The [preceding CPU job](https://github.com/AdaEngine/Ada/actions/runs/52866638164/job/163661450631) reported inaccessible program data and artifact constructors. This prevents the job from exercising actual shader export when renderer sources change.

Use the real AdaShaderGraphBaker product in the existing validation package graph. Stage only the two support sources that the isolated unit tests import. Keep all test inputs and executable-based scenarios, dependency visibility, and the production tool intact.
