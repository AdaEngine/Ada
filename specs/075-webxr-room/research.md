# Findings
BrowserApplication uses window frames. The immersive driver needs exclusive ownership. The SAGA host owns a separate GPU device from the loader. Its presentation callback must use this device. Native XR code already supports one simulation per pair. WebXR supplies right-handed view transforms and depth in zero to one with the WebGPU binding. Mirror Z once for AdaEngine.
