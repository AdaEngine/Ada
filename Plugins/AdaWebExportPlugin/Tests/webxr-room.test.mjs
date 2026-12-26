import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';

test('standalone web export selects the room without native loader dependencies', () => {
    const pkg = JSON.parse(execFileSync('swift', ['package', 'dump-package'], {
        env: { ...process.env, ADAENGINE_WEB_EXPORT: '1' }, encoding: 'utf8'
    }));
    assert.ok(pkg.products.some(p => p.name === 'WebXRRoom'), 'Missing browser room product');
    assert.ok(pkg.products.some(p => p.name === 'AdaWebPlayer'));
    assert.ok(!pkg.targets.some(t => t.name === 'COpenXR'));
    assert.equal(pkg.targets.find(t => t.name === 'WebXRRoom').path, 'Sources/OpenXRRoom');
});
