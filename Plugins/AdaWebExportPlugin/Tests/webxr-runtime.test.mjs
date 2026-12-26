import test from 'node:test';
import assert from 'node:assert/strict';
import { pathToFileURL } from 'node:url';
import { resolve } from 'node:path';

test('SAGA requests an XR adapter only for immersive presentation', async () => {
    const saga = resolve(process.env.ADAENGINE_SAGA_PACKAGE_PATH || '../SAGA', 'web/webgpu.mjs');
    const { openWebGPU } = await import(pathToFileURL(saga));
    const calls = [];
    const gpu = { requestAdapter: async options => { calls.push(options); return null; } };
    Object.defineProperty(navigator, 'gpu', { value: gpu, configurable: true });
    try {
        await assert.rejects(openWebGPU(null, { deferCanvas: true }), /No hardware/);
        assert.equal(calls.shift()?.xrCompatible, undefined);
        await assert.rejects(openWebGPU(null, { presentation: { xrCompatible: true } }), /No hardware/);
        assert.equal(calls[0]?.xrCompatible, true, 'Missing XR adapter negotiation');
    } finally { delete navigator.gpu; }
});
