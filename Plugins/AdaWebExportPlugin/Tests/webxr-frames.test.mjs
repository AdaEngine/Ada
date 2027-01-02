import test from 'node:test';
import assert from 'node:assert/strict';
import { RoomDriver, FrameStore, destinations, sampleSource, preview } from '../Runtime/webxr-room.mjs';

const views = ['left', 'right'].map(eye => ({ eye, transform: { matrix: preview(0, 10, 10).head } }));
const binding = { getViewSubImage: (_, view) => ({
    viewport: { x: 7, y: 1, width: 40, height: 32 }, colorTexture: 'pair',
    getViewDescriptor: () => ({ baseArrayLayer: view.eye === 'left' ? 0 : 1 })
}) };

test('borrowed layer destinations preserve viewport and array slice', () => {
    assert.equal(destinations(binding, {}, [views[0]]), null);
    assert.equal(destinations(binding, {}, [views[0], views[0]]), null);
    assert.deepEqual(destinations(binding, {}, views).map(x => x.origin), [[7,1,0],[7,1,1]]);
});

test('one frame in flight, tracking loss cancels a held trigger even during a slow draw', () => {
    const driver = new RoomDriver({}, {}, {});
    driver.store = { commit() {}, clear() {}, display() {} };
    const source = { handedness: 'left', targetRayMode: 'tracked-pointer', gripSpace: {}, targetRaySpace: {},
        gamepad: { mapping: 'xr-standard', buttons: [{value:1}, {value:0}] } };
    const frame = {
        session: { inputSources: [source] },
        getViewerPose: () => ({ views, transform: views[0].transform }),
        getPose: () => ({ transform: { matrix: views[0].transform.matrix, position: {x:0,y:0,z:0} } })
    };
    const draw = () => driver.draw(10, frame, {}, binding, {});
    const received = [];
    driver.next(value => received.push(value));
    draw();
    driver.next(value => received.push(value));
    draw();
    assert.equal(received.at(-1).left.trigger, 1);
    draw();
    assert.equal(received.length, 2);
    frame.getPose = () => null;
    draw();
    driver.next(value => received.push(value));
    assert.equal(received.at(-1), null, 'Tracking loss must interrupt in-flight work');
});

test('controller fallback velocity only uses continuous tracked motion', () => {
    const motion = new WeakMap();
    const source = {gripSpace:{}, targetRaySpace:{}, gamepad:{mapping:'xr-standard',buttons:[{value:.6},{value:1}]}};
    const input = (x, time) => sampleSource(source, {
        getPose: () => x == null ? null : { transform: { position: {x,y:0,z:0}, matrix:views[0].transform.matrix } }
    }, {}, time, motion);
    assert.equal(input(0, 0).squeeze, 1);
    assert.equal(input(.03, 10).velocity.x, 3);
    assert.equal(input(null, 20), null);
    assert.ok(!input(.1, 25).velocity);
});

test('hand order includes synthesized palm with preserved thumb and index slots', () => {
    const source = { hand: new Map(['wrist','middle-finger-phalanx-proximal','thumb-tip','index-finger-tip']
        .map((name,i) => [name,i+1])) };
    const sample = sampleSource(source, { getJointPose(index) {
        const matrix = views[0].transform.matrix.slice();
        matrix[12] = index;
        return { transform:{ matrix } };
    }}, {}, 0, new WeakMap());
    assert.equal(sample.joints.length, 26);
    assert.equal(sample.joints[0].pose[12], 1.5);
    assert.equal(sample.joints[5].pose[12], 3);
    assert.equal(sample.joints[10].pose[12], 4);
    assert.equal(sample.joints[25], null);
});

test('a partial pair cannot replace the last complete pair', () => {
    const store = new FrameStore({});
    store.front = ['old-left', 'old-right'];
    store.back = ['next-left'];
    store.written = 1;
    store.commit(2);
    assert.deepEqual(store.front, ['old-left', 'old-right']);
    store.back.push('next-right');
    store.written = 2;
    store.commit(2);
    assert.deepEqual(store.front, ['next-left', 'next-right']);
});

test('reject invalid eye labels and keep left first across reversed frames', () => {
    assert.equal(destinations(binding, {}, [views[0], {eye:'none'}]), null, 'Invalid eye pair');
    assert.deepEqual(destinations(binding, {}, [...views].reverse()).map(t=>t.origin[2]), [0,1]);
});

test('a short trigger tap retains the outside release pose while Swift is busy', () => {
    const driver = new RoomDriver({}, {}, {});
    driver.store = { commit() {}, clear() {}, display() {} };
    const source = { handedness:'right', targetRayMode:'tracked-pointer', gripSpace:{}, targetRaySpace:{},
        gamepad:{mapping:'xr-standard',buttons:[{value:0},{value:0}]} };
    const received = [];
    function step(x, trigger, ready) {
        source.gamepad.buttons[0].value = trigger;
        if (ready) driver.next(value => { if (value) received.push([value.right.trigger,value.right.aim[12]]); });
        const matrix = views[0].transform.matrix.slice();
        matrix[12] = x;
        driver.draw(10, {session:{inputSources:[source]},getViewerPose:()=>({views,transform:views[0].transform}),
            getPose:()=>({transform:{matrix,position:{x,y:0,z:0}}})}, {}, binding, {});
    }
    step(0,0,true);
    step(0,0,true);
    step(0,1,false);
    step(1,0,false);
    step(0,0,true);
    step(0,0,true);
    assert.deepEqual(received,[[0,0],[1,0],[0,1]],'Dropped input edges');
});
