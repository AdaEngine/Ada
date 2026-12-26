# Host contract

Opt in at build time with ADAENGINE_OPENXR=1. The VR host sets up the runtime before AdaRender creates a device. Supply one world setup and shared gameplay actions. A session can deliver stereo or skip a frame. Initialization failure returns an actionable error to the host. Android selects --openxr quest or --openxr pico with a verified loader. Windows uses the application-local loader and active system runtime.
