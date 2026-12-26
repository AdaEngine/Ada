import { StudioEditor } from './studio-editor.js';
import { captureLiveFrame } from './studio-capture.js';
// Fixed-runtime preview host. It receives sources only, never Cloud/provider credentials.
const protocol = 'ada-studio-preview-v1';
const requestedOrigin = new URLSearchParams(location.hash.slice(1)).get('studioParent');
const config = fetch('./studio-player-config.json', {cache:'no-store',credentials:'omit'}).then(r => {
  if (!r.ok) throw new Error('Studio preview configuration unavailable');
  return r.json();
});
const originalFetch = globalThis.fetch.bind(globalThis);
const logs = [];
let ready, failed, loaded = false, frameWaiter, currentResources;
let previousTestPointer;
let testMouseButtons = 0;
let activeRevision = null, lastDiagnostics = '';
let frameSample = null;
let editFrameID = null;
const gameReady = new Promise((resolve,reject) => {ready=resolve;failed=reject;});
gameReady.catch(()=>{});
for (const level of ['log','info','warn','error']) {
  const original = console[level].bind(console);
  console[level] = (...args) => {
    original(...args);
    const message = args.map(String).join(' ').slice(0,4096);
    logs.push(message);if(logs.length>200)logs.shift();
    if (message.includes('[AdaWebPlayer] Ready:')) ready();
    if (message.includes('[AdaWebPlayer] Startup failed:') || message.includes('[AdaWebPlayer] Load failed:')) failed(new Error(message));
  };
}
window.addEventListener('error', event => failed(new Error(event.message)));
window.addEventListener('unhandledrejection', () => failed(new Error('Game runtime failed')));
const safePath = path => typeof path === 'string' && path.length <= 512 && /^[a-zA-Z0-9_./-]+$/.test(path) && path.split('/').every(p=>p&&p!=='.'&&p!=='..');
const editor = new StudioEditor((type, value) => {
  parent.postMessage({protocol, event:'editor', type, value, revision:editor.revision}, requestedOrigin);
});
globalThis.__adaStudioPreview = true;
// The engine reports which scene frame is on screen so overlays stay on it.
globalThis.__adaStudioFramePrepared = () => editor.framePrepared();
globalThis.__adaStudioFramePresented = id => {
  editor.framePresented(id);
  if (editFrameID) countSceneFrame(editFrameID);
};
globalThis.__adaStudioFrameReady = id => {
  if (frameWaiter?.id === id) frameWaiter.resolve();
};

function countSceneFrame(id) {
  if (frameSample?.id === id && !document.hidden) frameSample.frames++;
}

function reportFrameRate(fps) {
  const frameTime = frameSample.frames > 0
    ? (performance.now() - frameSample.started) / frameSample.frames
    : null;
  parent.postMessage({protocol,event:'frame-rate',revision:frameSample.revision,fps,frameTime},requestedOrigin);
}

document.addEventListener('visibilitychange', () => {
  if (!frameSample) return;
  frameSample.started = performance.now();
  frameSample.frames = 0;
  frameSample.receivedFrame = false;
  if (document.hidden) reportFrameRate(null);
});

async function load(snapshot) {
  editor.cancel();editor.enabled=false;editor.svg.remove();
  if (snapshot.formatVersion !== 1 || !Array.isArray(snapshot.files) || snapshot.files.length > 512) throw new Error('Invalid source snapshot');
  const resources = new Map();let total=0;
  for (const file of snapshot.files) {
    if (!safePath(file.path) || resources.has(file.path.toLowerCase()) || typeof file.data !== 'string') throw new Error('Unsafe project file');
    const bytes = Uint8Array.from(atob(file.data), c=>c.charCodeAt(0));total+=bytes.length;
    if (bytes.length > 16*1024*1024 || total > 64*1024*1024) throw new Error('Preview project too large');
    resources.set(file.path.toLowerCase(), {path:file.path,bytes});
  }
  if (!resources.has('.ada/project.json')) throw new Error('Missing project metadata');
  const metadata=JSON.parse(new TextDecoder().decode(resources.get('.ada/project.json').bytes));
  if (metadata.build?.system!=='adascript') throw new Error('Preview supports AdaScript projects');
  const id = crypto.randomUUID();
  globalThis.__adaStudioRequestID = id;
  globalThis.__adaSoloMode = true;
  globalThis.__adaStudioEditMode = snapshot.editMode === true;
  globalThis.__adaStudioTestSession = snapshot.testSession === true && !globalThis.__adaStudioEditMode;
  globalThis.__adaStudioFixedTicks = globalThis.__adaStudioTestSession && snapshot.fixedTicks === true;
  globalThis.__adaStudioTestSuite = globalThis.__adaStudioTestSession && snapshot.testSuite === true;
  previousTestPointer = undefined;
  testMouseButtons = 0;
  frameSample = null;
  editFrameID = snapshot.editMode === true && !globalThis.__adaStudioTestSession ? id : null;
  const measureFPS = snapshot.debugFrameRate === true && !globalThis.__adaStudioEditMode;
  globalThis.__adaStudioCountFrame = measureFPS ? countSceneFrame : undefined;
  currentResources = resources;
  const frame = new Promise((resolve,reject) => {
    const timer = setTimeout(()=>reject(new Error('AdaEngine did not render the updated scene')),90000);
    frameWaiter = {id,resolve:()=>{clearTimeout(timer);resolve();},reject:error=>{clearTimeout(timer);reject(error);}};
  });
  frame.catch(()=>{});
  let cover=null;
  try {
  if (loaded) {
    cover=await holdFrame();
    if (typeof globalThis.__adaInstallStudioFiles !== 'function' || typeof globalThis.__adaStudioReload !== 'function') throw new Error('Update the fixed AdaPlayer to enable editor scene reload');
    globalThis.__adaInstallStudioFiles([...resources.values()]);
    const error = globalThis.__adaStudioReload(id);
    if (error) throw new Error(String(error));
  } else {
  // Only fixed local runtime resources are fetched; user files are mounted from the source snapshot.
  globalThis.fetch = async (input, init) => {
    const url = new URL(typeof input === 'string' || input instanceof URL ? input : input.url, location.href);
    if (url.origin === location.origin) {
      const base = new URL('./',location.href).pathname;
      if (url.pathname === base+'ada-resource-manifest.json') {
        const response = await originalFetch(input, {...init,credentials:'omit'});
        const manifest = (await response.json()).filter(entry=>!entry.path.startsWith('game/'));
        for (const file of currentResources.values()) manifest.push({path:'game/'+file.path,url:'game/'+file.path});
        return Response.json(manifest);
      }
      if (url.pathname.startsWith(base+'game/')) {
        const path = decodeURIComponent(url.pathname.slice((base+'game/').length));
        const file=currentResources.get(path.toLowerCase());
        return file ? new Response(file.bytes) : new Response('Not found',{status:404});
      }
    }
    return originalFetch(input,{...init,credentials:'omit'});
  };
  loaded = true;
  globalThis.__adaStudioStartup = (phase, completed, total) => {
    parent.postMessage({protocol, event:'startup-progress', revision:snapshot.revision, phase, completed, total}, requestedOrigin);
  };
  try {
    await import('./main.js');
    await gameReady;
  } finally {
    delete globalThis.__adaStudioStartup;
  }
  }
  await frame;
  await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)));
  const authoredCameras = new Map(editFrameID && Array.isArray(snapshot.cameras)
    ? snapshot.cameras.filter(entry => Array.isArray(entry) && typeof entry[0] === 'string'
        && ['perspective','orthographic'].includes(entry[1]?.projection))
        .map(([id,camera]) => [id,{projection:camera.projection,active:camera.active!==false}])
    : []);
  if(!globalThis.__adaStudioTestSuite)await editor.load(snapshot.editMode===true,snapshot.revision,metadata.runtime?.plugins?.preset,authoredCameras);
  if (cover && snapshot.editMode===true) await modelsSettled();
  activeRevision = snapshot.revision; lastDiagnostics = '';
  if (measureFPS) {
    frameSample = {id,revision:activeRevision,started:performance.now(),frames:0,receivedFrame:false};
  }
  return {ready:true, editMode:snapshot.editMode===true};
  } catch (error) {frameWaiter?.reject(error);throw error;}
  finally {cover?.remove();if(frameWaiter?.id===id)frameWaiter=null;}
}

// Runtime errors can arrive after the first rendered frame. Keep them attached
// to the accepted revision; failed candidate loads leave the old revision alone.
setInterval(() => {
  if (frameSample && !document.hidden) {
    const now = performance.now(), elapsed = now - frameSample.started;
    if (elapsed >= 500) {
      frameSample.receivedFrame ||= frameSample.frames > 0;
      if (frameSample.receivedFrame) reportFrameRate(Math.round(frameSample.frames * 1000 / elapsed));
      frameSample.frames = 0;
      frameSample.started = now;
    }
  }
  if (!activeRevision || typeof globalThis.__adaStudioTool !== 'function') return;
  try {
    const result = JSON.parse(globalThis.__adaStudioTool(JSON.stringify({name:'runtime-diagnostics'})));
    if (!Array.isArray(result.diagnostics)) return;
    const diagnostics = result.diagnostics.slice(-30).map(value=>String(value).slice(0,2000));
    const key = JSON.stringify(diagnostics);
    if (key === lastDiagnostics) return;
    lastDiagnostics = key;
    parent.postMessage({protocol,event:'runtime-diagnostics',revision:activeRevision,diagnostics},requestedOrigin);
  } catch { /* Startup and load errors are reported by the load response. */ }
}, 500);

// Replacing the world clears the canvas for a moment. Keep the last picture on
// screen until the new scene, and its models, are drawn.
async function holdFrame() {
  const canvas=document.querySelector('canvas');
  if(!loaded||!canvas||!canvas.width)return null;
  try {
    const cover=await captureLiveFrame(canvas,{maxWidth:canvas.width});
    const box=canvas.getBoundingClientRect();
    Object.assign(cover.style,{position:'fixed',left:box.left+'px',top:box.top+'px',width:box.width+'px',height:box.height+'px',pointerEvents:'none'});
    cover.setAttribute('aria-hidden','true');
    document.body.append(cover);
    return cover;
  } catch { return null; }
}
async function modelsSettled() {
  for(let attempt=0;attempt<50;attempt++) {
    const state=editor.native({type:'state'});
    if(!state.entities?.some(entity=>entity.agentPending))break;
    await new Promise(resolve=>setTimeout(resolve,100));
  }
  await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)));
}

async function execute(type,payload) {
  if(type==='agent-tool') {
    if(!loaded||typeof globalThis.__adaStudioTool!=='function')throw new Error('Update AdaPlayer to enable agent host tools');
    const tool=['test-snapshot','test-step','script-tests'].includes(payload?.name)?globalThis.__adaStudioTestTool:globalThis.__adaStudioTool;
    if(typeof tool!=='function')throw new Error('Update AdaPlayer to enable gameplay testing');
    const result=JSON.parse(await tool(JSON.stringify(payload)));
    if(result.error)throw new Error(result.error);
    return result;
  }
  if(type==='load')return load(payload);
  if(type==='logs')return logs;
  if(type==='editor')return editor.command(payload||{});
  if(type==='editor-input')return editor.input(payload||{});
  if(type==='view-telemetry') {
    if(!editFrameID || payload?.revision!==activeRevision) return {ok:false};
    frameSample = payload.enabled===true
      ? {id:editFrameID,revision:activeRevision,started:performance.now(),frames:0,receivedFrame:false}
      : null;
    return {ok:true};
  }
  const canvas=document.querySelector('canvas');
  if(!loaded||!canvas)throw new Error('Game is not ready');
  if(type==='test-pointer') {
    if(!globalThis.__adaStudioTestSession)throw new Error('Gameplay test session required');
    const {kind,phase,x,y,button=0}=payload;
    if(!['mouse','touch'].includes(kind)||!['down','move','up'].includes(phase)||
       ![x,y].every(value=>Number.isFinite(value)&&value>=0&&value<=1)||![0,1,2].includes(button))throw new Error('Invalid test pointer');
    const rect=canvas.getBoundingClientRect();
    const clientX=rect.left+x*rect.width,clientY=rect.top+y*rect.height;
    const mask=[1,4,2][button];
    if(kind==='mouse'&&phase==='down')testMouseButtons|=mask;
    if(kind==='mouse'&&phase==='up')testMouseButtons&=~mask;
    const movement=previousTestPointer?.kind===kind?previousTestPointer:{clientX,clientY};
    canvas.dispatchEvent(new PointerEvent(`pointer${phase}`, {
      bubbles:true,cancelable:true,pointerType:kind,pointerId:kind==='touch'?2:1,isPrimary:true,
      clientX,clientY,movementX:clientX-movement.clientX,movementY:clientY-movement.clientY,
      button:phase==='move'?-1:button,buttons:kind==='touch'?Number(phase!=='up'):testMouseButtons,
    }));
    previousTestPointer={kind,clientX,clientY};
    await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)));
    return {ok:true};
  }
  if(type==='capture') {
    let image;
    if(globalThis.__adaStudioTestSession) {
      const tool=globalThis.__adaStudioTestTool;
      if(typeof tool!=='function')throw new Error('Update AdaPlayer to enable gameplay testing');
      const result=JSON.parse(await tool(JSON.stringify({name:'test-capture',tick:payload?.tick})));
      if(result.error)throw new Error(result.error);
      const rendered=new Image();
      rendered.src=result.image;
      await rendered.decode();
      image=document.createElement('canvas');
      image.width=rendered.naturalWidth;
      image.height=rendered.naturalHeight;
      image.getContext('2d').drawImage(rendered,0,0);
    } else {
      image=await captureLiveFrame(canvas);
    }
    if(payload?.point) {
      const p=payload.point;
      if(![p.x,p.y].every(n=>Number.isFinite(n)&&n>=0&&n<=1))throw new Error('Invalid annotation point');
      const context=image.getContext('2d'), x=p.x*image.width, y=p.y*image.height;
      context.beginPath();context.arc(x,y,12,0,Math.PI*2);
      context.strokeStyle='#ffffff';context.lineWidth=5;context.stroke();
      context.strokeStyle='#795cff';context.lineWidth=3;context.stroke();
      context.beginPath();context.moveTo(x-5,y);context.lineTo(x+5,y);context.moveTo(x,y-5);context.lineTo(x,y+5);context.stroke();
      if(Number.isSafeInteger(payload.annotationNumber)&&payload.annotationNumber>0) {
        context.font='bold 18px sans-serif';context.lineWidth=4;context.strokeStyle='#111111';
        context.strokeText(String(payload.annotationNumber),Math.min(image.width-24,x+16),Math.max(20,y-14));
        context.fillStyle='#ffffff';context.fillText(String(payload.annotationNumber),Math.min(image.width-24,x+16),Math.max(20,y-14));
      }
    }
    let encoded=image.toDataURL('image/jpeg',0.65);
    for(const quality of [0.45,0.3,0.15]) {
      if(encoded.length<=96*1024)break;
      encoded=image.toDataURL('image/jpeg',quality);
    }
    if(encoded.length>96*1024)throw new Error('Camera frame exceeds the agent image budget');
    return encoded;
  }
  if(type==='input') {
    if(!['down','up','press'].includes(payload.phase)||!/^([a-zA-Z0-9]|Arrow(Left|Right|Up|Down)|Space|Enter|Escape)$/.test(payload.key||''))throw new Error('Unsupported input');
    if(typeof globalThis.__adaStudioTool!=='function')throw new Error('Update AdaPlayer to enable gameplay input');
    const isolated=globalThis.__adaStudioTestSession===true;
    const dispatch=async down=>{
      const tool=isolated?globalThis.__adaStudioTestTool:globalThis.__adaStudioTool;
      if(typeof tool!=='function')throw new Error('Update AdaPlayer to enable gameplay testing');
      const value=JSON.parse(await tool(JSON.stringify({name:isolated?'test-key':'game-input',key:payload.key,down})));
      if(value.error)throw new Error(value.error);
    };
    if(!isolated)canvas.focus();
    await dispatch(payload.phase!=='up');
    if(payload.phase==='press') {
      await new Promise(resolve=>setTimeout(resolve,Math.max(16,Math.min(5000,Number(payload.durationMs)||100))));
      await dispatch(false);
    }
    return {ok:true};
  }
  throw new Error('Unknown preview message');
}
window.addEventListener('message',async event=>{
  if(event.source!==parent||event.origin!==requestedOrigin||event.data?.protocol!==protocol||typeof event.data.id!=='string')return;
  try {
    const settings=await config;
    if(!Array.isArray(settings.allowedOrigins)||!settings.allowedOrigins.includes(event.origin))throw new Error('Studio origin not permitted');
    const value=await execute(event.data.type,event.data.payload);
    parent.postMessage({protocol,id:event.data.id,value},event.origin);
  } catch(error) {parent.postMessage({protocol,id:event.data.id,error:error.message||'Preview failed'},event.origin);}
});
