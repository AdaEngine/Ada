// Material codes: sky, terrain, basalt, sedges and rover. Static mesh data stays resident.
let stormShader = """
    struct View {
        eye: vec4f,
        right: vec4f,
        up: vec4f,
        forward: vec4f,
        rover: vec4f,
        left: vec4f,
        wheels: vec4f,
        contact: vec4f,
        dirt: vec4f,
    }
    struct Surface {
        @builtin(position) clip: vec4f,
        @location(0) world: vec4f,
        @location(1) normal: vec4f,
        @location(2) material: vec4f,
    }
    @group(0) @binding(1) var field: texture_2d<f32>;
    @group(0) @binding(2) var linearFilter: sampler;
    @group(0) @binding(3) var<uniform> view: View;
    @group(0) @binding(5) var outputField: texture_storage_2d<rgba16float, write>;

    @group(0) @binding(6) var scanFilter: sampler;
    @group(0) @binding(7) var overcast: texture_2d<f32>;
    @group(0) @binding(8) var gravelMap: texture_2d<f32>;
    @group(0) @binding(9) var gravelNormal: texture_2d<f32>;
    @group(0) @binding(10) var pebbleMap: texture_2d<f32>;
    @group(0) @binding(11) var pebbleNormal: texture_2d<f32>;
    @group(0) @binding(12) var basaltMap: texture_2d<f32>;
    @group(0) @binding(13) var basaltNormal: texture_2d<f32>;
    @group(0) @binding(14) var mossMap: texture_2d<f32>;
    @group(0) @binding(15) var mossNormal: texture_2d<f32>;

    @group(0) @binding(16) var riverView: texture_2d<f32>;
    @group(0) @binding(19) var coastMap: texture_2d<f32>;
    @group(0) @binding(20) var coastDetail: texture_2d<f32>;
    @group(0) @binding(17) var fogView: texture_2d<f32>;

    fn rotateWheel(p: vec3f, angle: f32) -> vec3f {
        let c = cos(angle);
        let s = sin(angle);
        return vec3f(p.x, c*p.y - s*p.z, s*p.y + c*p.z);
    }

    @vertex
    fn landscape(@location(0) point: vec4f, @location(1) normal: vec4f, @location(2) material: vec4f) -> Surface {
        return project(point,normal,material,1.);
    }

    @vertex
    fn mirrorVertex(@location(0) point: vec4f, @location(1) normal: vec4f, @location(2) material: vec4f) -> Surface {
        return project(point,normal,material,-1.);
    }

    fn birdPose(vertex: vec3f, seed: vec4f) -> vec3f {
        let t = view.eye.w;
        let phase = seed.w*42.;
        let bank = .37*sin(t*1.52+phase);
        let effort = smoothstep(-.4,.4,sin(t*1.71+phase));
        let flap = sin(t*(13.+seed.w*3.)+phase)*effort;
        let span = abs(vertex.z);
        let angle = .16+flap*.59+sign(vertex.z)*bank;
        let height = vertex.y + span*sin(angle) + max(.0,span-.57)*sin(t*14.+phase-.91)*.32*effort;
        let wing = vertex.z*cos(angle);
        let glide = vec3f(8.9*t,1.9*sin(phase+t*.98)+bank,-6.8*t+2.*sin(.75*t+phase));
        let yaw = -.74+bank*.67;
        let along = vec3f(cos(yaw),0.,sin(yaw));
        return seed.xyz+glide+along*vertex.x+vec3f(-along.z*wing,height,along.x*wing);
    }

    fn clod(vertex: vec3f, seed: vec4f) -> vec3f {
        let wheel = i32(seed.w);
        let axle = wheel % 3;
        let side = select(-1.,1.,wheel>=3);
        let bed = select(view.left[axle],view.wheels[axle],wheel>=3);
        let t = view.eye.w;
        let cycle = t*(1.21+seed.y*.86)+seed.x;
        let phase = fract(cycle);
        let launch = fract(seed.z+floor(cycle)*.38197);
        let moisture = .34+.34*view.contact.y+.32*(1.-smoothstep(.0,.54,bed));
        let weight = smoothstep(.0,.12,bed)*smoothstep(15.,15.25,t);
        let z = view.rover.z+(f32(axle)-1.)*1.42-.22;
        let flight = .29+.52*launch;
        let age = phase*flight;
        let origin = vec3f(side*(1.18+age*(.43+seed.y*3.1)),bed+.085+4.905*age*(flight-age),z-age*(5.4+seed.y*3.1));
        let size = weight*(1.-smoothstep(.78,1.,phase))*smoothstep(.0,.1,moisture-seed.z);
        let chip = rotateWheel(vertex,age*17.+seed.x*11.);
        return origin + size*chip;
    }

    fn bodyHeight(local: vec2f) -> f32 {
        return view.rover.y + local.y*view.rover.w + local.x*view.left.w;
    }

    fn beaconPosition() -> vec3f {
        let mount = vec2f(-.44,-.92);
        return vec3f(mount.x,2.01+bodyHeight(mount),mount.y+view.rover.z);
    }

    fn project(point: vec4f, normal: vec4f, material: vec4f, flip: f32) -> Surface {
        let lens = view.forward.w;
        let aspect = view.right.w;
        if point.w < -.5 {
            let ray = view.forward.xyz + lens * (point.x*aspect*view.right.xyz + point.y*view.up.xyz);
            return Surface(vec4f(point.xy,1.,1.), vec4f(ray,-1.),normal,material);
        }
        var p = point.xyz;
        var n = normal.xyz;
        if point.w > 11.5 {
            // Sink only the outer fringe before crossing a world tile boundary.
            let fringe = .5+.27*sin(p.x*1.83+p.z*.47)+.23*sin(p.z*2.35-p.x*.96);
            let fade = smoothstep(6.6+4.8*fringe,13.3+3.8*fringe,distance(p,view.eye.xyz));
            if point.w < 14.5 || point.w > 15.5 {
                p.y = mix(p.y,normal.w-.26,fade);
            }
            if point.w > 14.5 && material.z < 3.5 {
                let breeze = sin(2.4*view.eye.w+p.z*.8+p.x*1.72);
                p.x += material.w*material.w*.042*breeze;
            }
            if point.w > 12.5 && point.w < 13.5 {
                p.x += material.y*.038*sin(2.4*view.eye.w+p.z*.8+p.x*1.72);
            }
        } else if point.w > 8.5 {
            if point.w > 10.5 {
                p.x += .014*sin(view.eye.w*3.1+p.z)*material.y*material.y;
            }
        } else if point.w > 7.5 {
            p = birdPose(p,material);
        } else if point.w > 6.5 {
            p = clod(p,material);
        } else if point.w == 0. && view.eye.w >= 15. && p.y > .05 && p.z > -130. {
            let q = abs(abs(p.x)-1.);
            let weight = smoothstep(-1.42,1.42,view.rover.z-p.z);
            let lip = .033*(1.-smoothstep(.0,.13,abs(q-.25)));
            p.y += (1.-material.w)*weight*(lip-.049*(1.-smoothstep(.0,.24,q)))*smoothstep(.05,.16,p.y);
        } else if point.w > 3.5 && point.w < 4.5 {
            let time = view.eye.w;
            let phase = fract(material.x + time * (1.3 + material.y*.72));
            let side = select(-1.,1.,material.z>.5);
            let axle = min(2,i32(material.w*3.));
            let z = view.rover.z + f32(axle)*1.42-1.42;
            let bed = select(view.left[axle],view.wheels[axle],side>0.);
            let spray = smoothstep(.0,.13,-bed)*phase*(1.-phase);
            let origin = vec3f(side*(1.14+phase*(.26+material.y*1.28)),3.1*spray*material.w-.035,z+.35-phase*3.1);
            let speed = vec3f(side*(.26+material.y*1.28),3.1*material.w*(1.-2.*phase),-3.1);
            let projected = vec2f(dot(speed,view.right.xyz),dot(speed,view.up.xyz));
            let axis = projected / max(.05,length(projected));
            let uv = vec2f(axis.y,-axis.x)*p.x + axis*p.y;
            p = origin + view.right.xyz*uv.x + view.up.xyz*uv.y;
            if spray <= 0. { p.y = -4.; }
        } else if point.w > 2.5 && point.w < 3.5 {
            if material.w >= 0. {
                let axle = i32(material.w) % 3;
                let pivot = vec3f(0.,.54,(f32(axle)-1.)*1.42);
                let angle = view.rover.z / .54;
                p = rotateWheel(p - pivot,angle) + pivot;
                p.y += select(view.left[axle],view.wheels[axle],material.w > 2.5);
                n = rotateWheel(n,angle);
            } else {
                p.y += bodyHeight(p.xz);
                n = normalize(n-vec3f(view.left.w,.0,view.rover.w)*n.y);
            }
            p.z += view.rover.z;
        } else if point.w > 1.5 && point.w < 2.5 {
            p.x += .048*sin(view.eye.w*3.1+p.z)*smoothstep(.0,.24,p.y-material.x);
        }
        // Let the river details emerge below their projected pixel size.
        if view.up.w < .5 && view.eye.w < 12. && point.w > .5 && point.w < 2.5 && abs(p.z)<190. && abs(p.x)<90. {
            p.y -= (1.-smoothstep(10.,12.,view.eye.w))*3.5;
        }
        let delta = vec3f(p.x,p.y*flip,p.z) - view.eye.xyz;
        let z = dot(delta,view.forward.xyz);
        let clip = vec4f(dot(delta,view.right.xyz)/(aspect*lens), dot(delta,view.up.xyz)/lens,z-.28,z);
        return Surface(clip,vec4f(p,point.w),vec4f(n,normal.w),material);
    }

    fn random(cell: vec2u) -> f32 {
        var h = cell.x * 1597334677u ^ cell.y * 3812015801u;
        h = (h ^ (h >> 16u)) * 0x7feb352du;
        h = (h ^ (h >> 15u)) * 0x846ca68bu;
        return f32((h ^ (h >> 16u)) >> 8u) / 16777216.;
    }
    fn octave(uv: vec2f, scale: u32) -> f32 {
        let q = uv * f32(scale);
        let b = vec2u(q);
        let f = smoothstep(vec2f(0.), vec2f(1.),fract(q));
        let mask = vec2u(scale-1u);
        let a = mix(random(b & mask), random((b + vec2u(1,0)) & mask),f.x);
        let c = mix(random((b + vec2u(0,1)) & mask),random((b+1u) & mask),f.x);
        return mix(a,c,f.y);
    }
    @compute @workgroup_size(8,8,1)
    fn bakeNoise(@builtin(global_invocation_id) id: vec3u) {
        let uv = (vec2f(id.xy)+.5)/1024.;
        let small = .45*octave(uv,64u)+.25*octave(uv,128u)+.18*octave(uv,256u)+.12*octave(uv,512u);
        let n = .38*octave(uv,8u)+.26*octave(uv,16u)+.18*octave(uv,32u)+.18*small;
        textureStore(outputField,vec2i(id.xy),vec4f(n,small,octave(uv,16u),random(id.xy)));
    }
    fn tex(uv: vec2f) -> vec4f {
        return textureSampleLevel(field,linearFilter,uv,0.);
    }
    fn cloud(uv: vec2f) -> f32 {
        let q = uv + view.eye.w * vec2f(.00085,.00013);
        let v = tex(q);
        return v.r + .19*(tex(q*3.4+v.g*.042).r-.5);
    }

    fn weather(ray: vec3f) -> vec3f {
        let u = .534 + atan2(ray.x,ray.z)*.15915494 + view.eye.w*.00034;
        let v = clamp(.946 - asin(clamp(ray.y,0.,1.))*1.15,.007,.98);
        let sample = textureSampleLevel(overcast,linearFilter,vec2f(u,v),0.).rgb;
        let lum = dot(sample,vec3f(.30,.58,.12));
        let base = pow(max(.01,lum),4.42);
        return vec3f(.019,.032,.054) + mix(vec3f(.48,.69,.88),vec3f(1.,.96,.89),lum*lum)*base*1.52;
    }

    // Angular width grows with distance below the break in the cloud deck.
    // Sky and land share the same fan, attenuated by the visible path through air.
    fn shafts(ray: vec3f, distanceToSurface: f32) -> vec3f {
        if view.eye.w >= 15. || ray.y > .14 || ray.y < -.35 || distanceToSurface < 200. { return vec3f(0.); }
        let h = .133-ray.y;
        let x = (ray.x-.054)/(.074+max(.0,h)) + view.eye.w*.006;
        let gap = tex(vec2f(.039*x,.237+view.eye.w*.0008));
        let v = .66*gap.z+.34*gap.g;
        let bars = smoothstep(.48,.81,v) + .79*exp(-abs(x-.17)*24.)+.58*exp(-abs(x+.37)*26.)
            + .38*exp(-abs(x+.17)*42.)+.36*exp(-abs(x-.44)*28.);
        let fan = (1.-smoothstep(.41,1.35,abs(x)))*smoothstep(.0,.041,h);
        let path = smoothstep(200.,2850.,distanceToSurface)*(1.-smoothstep(.08,.47,h));
        return vec3f(1.,.904,.746)*fan*path*(.002+.158*bars);
    }

    // Integrate an advected, broken layer from its base towards the sunlit upper surface.
    fn sky(ray: vec3f) -> vec3f {
        let aerial = view.eye.w < 15.;
        let sun = normalize(select(vec3f(-.19,.166,1.),vec3f(.054,.123,1.),aerial));
        let a = max(0.,dot(ray,sun));
        let glare = pow(a,18.);
        let silver = pow(a,155.);
        let base = vec3f(.134,.202,.298) + glare*.32 + silver*vec3f(1.7,1.56,1.32);
        var trans = 1.;
        var glow = vec3f(0.);
        let plane = max(.064,ray.y+.034);
        let direction = ray.xz / plane;
        let wind = view.eye.w*vec2f(.00085,.00013);
        let q = (view.eye.xz + direction*(1100.-view.eye.y))*.000045 + wind;
        let delta = direction*.000045*410.;
        for(var i=0; i<8; i+=1) {
            let level = (f32(i)+.5)/8.;
            let u = q + delta*level*.43;
            let p = tex(u);
            let breakup = tex(u*5.71 + p.g*.025 + level*.014);
            let fine = tex(u*15.3 + .024*breakup.g);
            let v = .65*p.x + .22*breakup.x + .08*breakup.y + .05*fine.g;
            let body = v - pow(abs(level-.5),2.)*.43 - silver*.12;
            let thick = smoothstep(.328,.634,body);

            let sunSample = tex(u + vec2f(-.002,.007)).x;
            let lit = smoothstep(.0,.45,level) + .51*(1.-smoothstep(.32,.6,body)) + (v-sunSample)*.84;
            let color = mix(vec3f(.018,.034,.054),vec3f(.18,.227,.28),lit*.63);
            let scattering = vec3f(.58,.559,.51)*(lit*lit)*(glare*.59+silver*.74);
            let opacity = 1.-exp(-thick*.495/max(.18,ray.y));
            glow += (color + scattering)*opacity*trans;
            trans *= 1.-opacity;
        }
        let horizon = vec3f(.24,.305,.36)+.18*glare+silver*.52;
        let cloudVolume = glow + base * trans + silver * vec3f(.45,.431,.408);
        let silverLining = weather(ray)*(.67+.66*glare) + silver * vec3f(.62,.54,.42);
        let clear = mix(horizon,mix(cloudVolume,silverLining,.66),smoothstep(.0,.108,ray.y));
        if aerial {
            let cloudUV = ray.xy*vec2f(.89,1.98)+wind*1.6;
            let cover = tex(cloudUV);
            let wisps = tex(cloudUV*3.1+cover.g*.032);
            let billow = .58*cover.x+.25*wisps.x+.11*cover.y+.06*wisps.y;
            let broken = smoothstep(.29,.71,billow);
            let slit = vec2f(ray.x-.054,(ray.y-.111)*4.1+(billow-.5)*.28);
            let rim = exp(-dot(slit,slit)*26.);
            let opening = smoothstep(.345,.626,billow+.048*rim);
            let deck = mix(vec3f(.023,.037,.057),clear*.35,broken*.75+.13);
            let lining = rim*(.026+pow(opening,3.)*1.52);
            let skyLight = mix(horizon*.48,deck,smoothstep(.0,.089,ray.y+(billow-.5)*.117));
            let seaEdge = ray.y + view.eye.y*ray.z/(15200.-view.eye.z);
            let sunPath = exp(-abs(seaEdge)*394.-abs(ray.x-.054)*13.);
            let horizonLight = vec3f(.84,.72,.56)*sunPath;
            return skyLight + lining*vec3f(1.,.884,.71)+horizonLight + shafts(ray,10000.);
        }
        let storm = clear*vec3f(.35,.38,.43) + vec3f(.012,.017,.025);
        if view.contact.y == 0. { return clear; }
        let sheet = tex(vec2f(ray.x-ray.y*.16,ray.y*.09)-vec2f(.0014,0.)*view.eye.w);
        let wash = (1.-smoothstep(.02,.35,ray.y))*view.contact.x;
        let veil = mix(storm,vec3f(.102,.132,.169),wash*(.44+.51*sheet.x));
        let fall = (1.-smoothstep(.0,.181,ray.y))*(.26+sheet.y*.18);
        let backlight = pow(max(.0,dot(ray,normalize(vec3f(-.19,.015,1.)))),38.);
        return mix(clear,veil,view.contact.y)+fall*backlight*view.contact.z;
    }

    fn hull(p: vec3f, ray: vec3f, tone: f32) -> vec3f {
        let local = vec2f(p.x-(\(Contact.center.x)),p.y-\(Contact.center.y)-(p.x-(\(Contact.center.x)))*\(Contact.slope));
        let tile = floor(local*vec2f(.038,.085));
        let panel = tex(tile*.017);
        let haze = tex(vec2f(ray.x-ray.y*.16,ray.y*.09)-vec2f(.0014,0.)*view.eye.w);
        let plate = vec3f(.031,.047,.067)*tone*(.71+.42*panel.g+.31*panel.w);
        let mist = clamp(.15+.45*(1.-smoothstep(-230.,126.,local.y))+.21*(haze.y-.5),.05,.75);
        let metal = mix(plate,vec3f(.199,.262,.33),mist);
        let lamp = tone > 3.;
        let fade = select(view.contact.z,view.contact.w,lamp);
        let color = select(metal,vec3f(.56,.89,1.24),lamp);
        if fade >= 1. { return color; }
        return mix(sky(ray),color,fade);
    }

    fn rainRing(p: vec2f, d: f32) -> f32 {
        if view.contact.x <= 0. || d > 32. { return 0.; }
        let uv = p*2.7;
        let seed = tex(floor(uv)*.017);
        let age = fract(seed.w*7.+view.eye.w*2.9);
        let radius = length(fract(uv)-.5-(seed.xy-.5)*.51);
        let edge = abs(radius-.31*age);
        return (1.-smoothstep(.0,.053,edge))*(1.-age)*view.contact.x*(1.-smoothstep(14.,32.,d));
    }

    fn imprint(color: vec3f, p: vec3f, d: f32, grit: vec4f, surf: f32) -> vec3f {
        let behind = view.rover.z-p.z;
        let offset = abs(p.x)-1.;
        if abs(offset) > .4 || behind < -1.42 || p.z < -130. || p.y <= .0 || surf > .95 || view.eye.w < 15. {
            return color;
        }
        let pressure = .52*smoothstep(-1.42,-1.30,behind)+.24*smoothstep(.0,.12,behind)+.24*smoothstep(1.42,1.54,behind);
        let q = abs(offset + .065*(grit.y-.5)+.013*(grit.w-.5));
        let rut = 1.-smoothstep(.177,.237,q);
        let lip = 1.-smoothstep(.03,.095,abs(q-.256));
        let phase = fract((p.z-.68*q)*2.78);
        let ridge = 1.-smoothstep(.035,.16,abs(phase-.22));
        let groove = smoothstep(.3,.52,phase)*(1.-smoothstep(.8,1.,phase));
        let detail = (1.-smoothstep(16.,38.,d))*(1.-.56*view.contact.y*smoothstep(13.,64.,behind));
        let silver = vec3f(.19,.235,.273)*(.38+.62*grit.y);
        let moisture = view.contact.y;
        let wetTrack = .17+detail*(ridge*(.38+.43*moisture)-groove*.112);
        let track = color*(.42+.17*grit.w)+silver*wetTrack*(.49+.51*moisture);

        let edge = color*(.19+.45*grit.g)+silver*.073*grit.w;
        let mud = mix(mix(color,edge,lip),max(track,vec3f(.003)),rut);
        return mix(color,mud,pressure*(1.-surf));

    }
    fn screenPoint(ray: vec3f) -> vec2f {
        let span = max(.0001,dot(ray,view.forward.xyz)*view.forward.w);
        return .5 + vec2f(dot(ray,view.right.xyz)/view.right.w,-dot(ray,view.up.xyz)) * (.5/span);
    }

    fn water(p: vec3f, ray: vec3f, d: f32, ripple: vec4f, depth: f32, bed: vec3f) -> vec3f {
        let t = view.eye.w;
        let local = p.xz - view.rover.xz;
        let strength = 1.-smoothstep(54.,210.,d);
        let age = max(.0,(1.42-local.y)/6.);
        let foam = tex(p.xz*.16 + vec2f(.036*t,age*.08));
        let flow = p.xz + vec2f(.62,.27)*t;
        let stream = vec2f(dot(flow,vec2f(.91,.42)),dot(flow,vec2f(-.42,.91)));
        let v = tex(stream*vec2f(.032,.119));
        let swell = tex(stream*vec2f(.082,.216)+v.xy*.036-.012*t);
        let lines = tex(p.xz*vec2f(.032,.39)+.018*t).z;
        let drift = local.x+.49*age;
        let trail = abs(abs(drift)-1.);
        let spread = abs(trail-age*.56+.27*(foam.x-.5)*(1.+age));
        let broken = 1.-smoothstep(.0,.32+age*.24,spread);
        let touch = smoothstep(-.028,.105,depth);
        let axle = clamp(round(local.y/1.42),-1.,1.);
        let radius = length(vec2f(abs(local.x)-1.,local.y-axle*1.42));
        let collar = 1.-smoothstep(.21,.72,radius+.16*(foam.g-.5));
        let wake = (1.-smoothstep(.0,3.8,age))*broken*(1.-smoothstep(1.42,1.96,local.y))*touch;
        let chop = .66*wake + collar*touch;
        let wave = (v.xy-.5)*vec2f(.064,.12) + (swell.yz-.5)*vec2f(.048,.068) + (ripple.xy-.5)*.021;
        let curl = sin(spread*24.-age*10.+foam.x*2.)*wake;
        let normalXZ = (wave*1.52 + (foam.yz-.5)*chop*.24 + vec2f(curl*.061,curl*.033))*strength;
        let normal = normalize(vec3f(normalXZ.x,1.,normalXZ.y));
        let reflected = reflect(ray,normal);
        let sun = normalize(vec3f(-.15,.18,1.));
        let glitter = pow(max(.0,dot(reflected,sun)),195.);
        let fresnel = .024+.976*pow(1.-clamp(dot(-ray,normal),.0,1.),5.);
        let skyLight = mix(vec3f(.15,.199,.26),weather(reflected),.54);
        let bend = vec2f(normalXZ.x*.27,normalXZ.y*.48);
        let uv = screenPoint(ray);
        let samplePoint = clamp(uv+bend,vec2f(.002),vec2f(.998));
        let scene = textureSampleLevel(riverView,linearFilter,samplePoint,0.);
        let mirror = mix(skyLight,scene.rgb,clamp(scene.a,.0,1.));
        let path = max(.0,depth)/max(.36,-ray.y+.24);
        let transmit = exp(-vec3f(6.7,3.6,2.95)*path);
        let river = mix(vec3f(.011,.026,.037),vec3f(.028,.057,.063),v.x);
        let stones = bed*(1.28+1.9*ripple.g)+vec3f(.004,.009,.012);
        let submerged = mix(river,stones,transmit);
        let bank = smoothstep(.0,.095,depth+.025+.017*(ripple.x-.5));
        let skyWeight = mix(.098,.92,fresnel)*(.18+.82*bank);
        var col = mix(submerged,mirror,skyWeight);
        let cloudy = cloud(reflected.xz*.19 + vec2f(0.,.26));
        let sunDrop = max(.0,dot(reflected,sun));
        let sheen = pow(sunDrop,34.)*(.06+.21*lines)*(.32+.68*bank);
        col += vec3f(.94,.91,.82)*(glitter*(.28+.47*swell.y)+sheen)*(.48+.52*cloudy);
        let source = beaconPosition();
        let reflectedRay = mix(reflect(ray,vec3f(0.,1.,0.)),reflected,.33);
        let echo = p.xz - source.xz + reflectedRay.xz*(source.y/max(.012,reflectedRay.y));
        col += exp(-abs(echo.x)*6.-abs(echo.y)*.71)*vec3f(1.8,.47,.029)*bank*smoothstep(.0,.08,reflectedRay.y);
        let froth = smoothstep(.45,.83,foam.y+foam.w*.13+.11*lines);
        col += vec3f(.55,.67,.73)*chop*froth*(.65+.35*bank);
        let distantWater = smoothstep(97.,600.,d);
        let streak = exp(-abs(ray.x-.054)*8.)*(.44+1.23*lines);
        let riffle = tex(p.xz*vec2f(.0018,.017)+.0017*t).y;
        let flash = pow(max(.0,1.-abs(ray.x-.062)*2.),6.)*smoothstep(.39,.68,riffle);
        let silver = vec3f(.086,.126,.159)*(.64+.81*riffle)+vec3f(.94,.88,.79)*(streak*.53+flash*.96);
        return mix(col,silver,distantWater);
    }
    // Round impacts with ragged rims. Each cell has its own deposition threshold.
    fn splatter(uv: vec2f, load: f32, flow: f32, grain: f32) -> f32 {
        let seed = tex(floor(uv)*.0731);
        let q = fract(uv)-.5-(seed.xy-.5)*.51;
        let onset = smoothstep(seed.w*.93,seed.w*.93+.074,load);
        let drop = vec2f(q.x,q.y+clamp(-q.y,.0,flow*.29*seed.z));
        let radius = (.034+.224*seed.z)*(.48+.79*grain)*onset;
        return (1.-smoothstep(.69*radius,radius+.027,length(drop)))*onset;
    }

    // Invert the chassis shear or spin once for both the finish and the loose dirt.
    fn roverLocal(p: vec3f, id: f32) -> vec3f {
        if id < .0 {
            let z = p.z-view.rover.z;
            return vec3f(p.x,p.y-bodyHeight(vec2f(p.x,z)),z);
        }
        let axle = i32(round(id))%3;
        let h = select(view.left[axle],view.wheels[axle],id>2.5);
        let pivot = vec3f(.0,h+.54,view.rover.z+(f32(axle)-1.)*1.42);
        return rotateWheel(p-pivot,-view.rover.z/.54)+vec3f(.0,.54,.0);
    }

    // Preserve the width of the grain across the lugs. Fold the arc at both poles
    // to avoid a wrap discontinuity in the non-periodic splatter coordinates.
    fn treadUV(local: vec3f) -> vec2f {
        let q = local.yz-vec2f(.54,.0);
        let arc = atan2(abs(q.y),q.x+.00001)*.51;
        return vec2f(local.x+.019*q.y,arc);
    }

    // Shift only the wear maps. Mechanical rings, fastener seats and suspension
    // use the unshifted wheel position. The mirrored camera sees the same finish.
    fn wearOffset(id: f32) -> vec2f {
        if id < .0 { return vec2f(.0); }
        return fract((round(id)+1.)*vec2f(.75487766,.56984029))*6.13;
    }

    fn deposits(color: vec3f, local: vec3f, n: vec3f, id: f32, finish: f32, d: f32) -> vec3f {
        let side = abs(n.x)>.53 || id >= .0;
        let chart = vec2f(select(local.x,local.z,side)+local.x*.19,local.y);
        let uv = select(chart,treadUV(local),id>=.0 && length(local.yz-vec2f(.54,.0))>.49)+wearOffset(id);
        let dirt = view.dirt;
        let breakup = tex(uv*.047);
        let grain = tex(uv*.34);
        let flank = smoothstep(.05,.91,abs(local.x));
        let sprayHeight = 1.15+flank*.44+.48*(breakup.x-.5)+.22*(grain.y-.5);
        let wet = dirt.z;
        let old = splatter(uv*5.7,dirt.x,dirt.w,grain.y);
        let fresh = splatter(uv*6.37+.27,dirt.y,dirt.w,grain.y);
        let dust = splatter(uv*19.7+.17,dirt.x+dirt.y,dirt.w,grain.w);
        let stain = smoothstep(.41,.78,breakup.y+.35*(grain.x-.5)+.22*grain.w);
        let caked = .81*(dirt.x+dirt.y)*stain*(1.-smoothstep(.85,1.48,local.y));
        let mask = max(max(old,fresh),max(caked,dust*.84));
        let falloff = 1.-smoothstep(sprayHeight-.12,sprayHeight+.16,local.y);
        let earth = mix(vec3f(.069,.052,.037),vec3f(.031,.023,.018),wet);
        let fleck = smoothstep(.34,.7,grain.y+.16*(breakup.x-.5));
        let mud = earth*(.28+1.14*breakup.y+.42*grain.w)+vec3f(.032,.039,.045)*wet*grain.x;
        let fine = 1.-smoothstep(3.,21.,d);
        let relief = smoothstep(.28,.62,grain.x+.42*(grain.y-.5)+.21*(grain.w-.5));
        let crust = caked*(.19+.57*relief);
        let splashes = max(max(old,fresh),dust*.78)*(.35+.65*fleck);
        let patina = max(crust,splashes)*falloff;
        let recess = select(.35,.52,finish>2.5 && finish<3.5);
        let retention = select(.89,recess,id>=.0);
        let dirtMask = mix(mask*falloff*select(.94,.7,id>=.0),patina*retention,fine);
        return mix(color,mud,clamp(dirtMask,.0,.97));
    }

    // Broad sky and ground lobes keep a brushed surface readable even under the fender.
    fn roverSurface(input: Surface, ray: vec3f, d: f32, local: vec3f) -> vec3f {
        let id = input.material.w;
        let wheel = id >= .0;
        let finish = round(input.normal.w);
        let tyre = finish == 2. || finish == 3. || finish == 8.;
        let ring = finish == 4.;
        let stud = finish == 5. || finish == 7.;
        let orange = input.material.r > .4;
        let n = normalize(input.normal.xyz);
        let p = input.world.xyz;
        let q = local.yz-vec2f(.54,.0);
        let radius = length(q);
        let faceUV = q+vec2f(.19,.62)*abs(local.x);
        let shellUV = select(faceUV,treadUV(local),radius>.49);
        let uv = select(local.zy+local.x*vec2f(.48,.79),shellUV,wheel)+wearOffset(id);
        let fine = 1.-smoothstep(2.2,15.,d);
        let scuff = tex(uv*.123+vec2f(.13,.41));
        let pore = tex(uv*.78);
        let grain = tex(uv*1.61);
        let rough = (.53*(pore.y-.5)+.31*(grain.g-.5)+.16*(pore.w-.5))*fine;
        let perturbed = normalize(n + vec3f(pore.x-.5,grain.y-.5,pore.y-.5)*fine*select(.075,.21,tyre));
        let v = clamp(abs(dot(perturbed,ray)),.0,1.);
        let glancing = pow(1.-v,3.);
        let refl = reflect(ray,perturbed);
        let reflection = smoothstep(-.4,.74,refl.y);
        let sun = normalize(vec3f(-.37,.69,.62));
        let spec = max(.0,dot(refl,sun));
        let dome = weather(normalize(vec3f(refl.x,max(.08,refl.y),refl.z)));
        let wet = max(view.contact.y,view.dirt.z);
        let light = .39+.4*max(.0,n.y)+.54*max(.0,dot(perturbed,sun));
        let shade = smoothstep(.03,1.3,p.y-view.rover.y);
        if tyre {
            let band = smoothstep(.333,.344,radius)*(1.-smoothstep(.451,.458,radius));
            let groove = smoothstep(.58,.98,cos((radius-.347)*690.))*band;
            let mould = smoothstep(.0,.003,abs(radius-.323))*smoothstep(.0,.004,abs(radius-.466));
            let wall = select(0.,1.,finish==2.);
            let worn = select(.0,1.,finish==8.);
            let skin = (.77+.53*scuff.y+rough*1.6)*(1.-.39*wall*groove*fine);
            let black = vec3f(.014,.016,.018)*skin*(.51+light*.81+.29*worn);
            let diffuse = vec3f(.014,.016,.019)*(.09+reflection*.77+glancing*1.42+pow(spec,7.)*.79);
            let edge = vec3f(.023,.026,.027)*(worn*.77+(1.-mould)*wall*.6)*(.51+scuff.z)*fine;
            let damp = dome*(.008+.038*glancing+pow(spec,24.)*.086)*wet;
            return (black+diffuse+edge+damp)*(.56+.44*shade);
        }
        let side = smoothstep(.62,.95,abs(n.x));
        let seam = abs(abs(local.z)-.71);
        let line = (1.-smoothstep(.002,.006,seam))*side*select(1.,.0,wheel)*fine;
        let border = min(abs(local.y-1.315),abs(local.y-1.585));
        let panelEdge = (1.-smoothstep(.0,.034,min(border,seam)))*side;
        let lip = select(.0,1.,finish==1. || stud);
        let zone = select(max(lip,panelEdge),max(lip,1.-smoothstep(.0,.019,abs(radius-.231))),wheel);
        let grainLine = tex(vec2f(uv.x*.058,uv.y*1.72)+scuff.xy*.008);
        let scratch = smoothstep(.76,.91,grainLine.g+.28*(pore.r-.5))*fine;
        let exposed = smoothstep(.51,.76,.44*zone+.41*scuff.y+.21*grain.x+rough+.23*scratch);
        let rust = exposed*smoothstep(.46,.79,.51*scuff.z+.49*pore.z+.81*rough+.16*(pore.g-.5))*select(1.,.39,wheel);
        let brushed = select(grainLine.y,.5+.28*cos(radius*1720.)+.19*cos(radius*751.),ring);
        let textureFactor = 1.+.29*(scuff.y-.5)+.87*rough+.22*(brushed-.5)*fine;
        let specular = select(.17,.048,orange)+.095*wet+.18*lip+.12*exposed;
        let gloss = (.05+.27*reflection+.19*glancing+pow(spec,14.)*.51)*vec3f(.71,.83,1.);
        let skyTint = dome*(.11+.46*reflection+.32*glancing);
        let reflectionColor = (gloss+skyTint)*specular;
        let base = input.material.rgb*light*textureFactor;
        let edge = vec3f(.17,.18,.184)*(.34+.68*light)*textureFactor;
        var col = mix(base,edge,exposed*(.52+.37*lip)) + reflectionColor;
        // The recessed wheel bowl masks the sky behind the rim and around each nut.
        if wheel {
            let rolled = rotateWheel(vec3f(.0,q),view.rover.z/.54).yz;
            let sweep = dot(rolled,vec2f(.79,.613))/max(.001,radius);
            let polish = .44+.56*sweep*sweep;
            let machining = 1.+.26*(brushed-.5)*fine;
            let dark = .45+.23*smoothstep(-.88,.8,n.y);
            col *= select(.55,dark,stud);
            if ring {
                col *= polish*machining;
                col += vec3f(.048,.051,.056)*polish*(.42+.58*light);
            }
            if finish == 6. {
                let angle = atan2(q.y,q.x+.00001);
                let bolt = abs(sin(4.*angle))*.046;
                let recess = length(vec2f(radius-.183,bolt));
                let well = smoothstep(.024,.043,recess);
                let bevel = smoothstep(.0,.017,abs(radius-.215));
                col *= (.19+.81*well)*(.53+.47*bevel);
                let track = max(abs(radius-.084),abs(sin(angle*4.))*.019);
                let inset = 1.-smoothstep(.008,.011,track);
                col *= 1.-inset*.82;
                col += vec3f(.079,.081,.078)*(1.-smoothstep(.0,.002,abs(track-.011)))*fine;
            }
        } else {
            let under = (1.-smoothstep(1.19,1.34,local.y))*side;
            let brushedPaint = smoothstep(.74,.97,grainLine.z+.15*(pore.y-.5))*fine;
            col *= (1.-.39*under)*(.93+.07*scuff.x);
            col += vec3f(.048,.049,.043)*brushedPaint*exposed;
        }
        let oxide = mix(vec3f(.045,.018,.009),vec3f(.218,.062,.015),pore.g)*(.36+.83*light);
        col = mix(col,oxide,rust*.91);
        col *= (1.-line*.81)*(.56+.44*shade);
        return col;
    }
    fn bankUV(p: vec3f) -> vec2f {
        return vec2f(.82*p.x+.572*p.z,p.y*.92-.572*p.x+.82*p.z);
    }

    // Carry the lobes and cool creases of the close cushions into the sloping turf.
    fn distantTurf(p: vec3f, n: vec3f, d: f32, ground: vec3f, cover: f32) -> vec3f {
        let q = p.xz*.115;
        let warp = tex(q*.41).xy-.5;
        let clumps = tex(q+warp*.012);
        let tuft = smoothstep(.16,.84,.42*clumps.z+.58*clumps.y+.22*(warp.x));
        let level = clamp(log2(d*.91),.0,8.);
        let fibre = textureSampleLevel(mossMap,scanFilter,p.xz*.87+warp*.12,level).g;
        let base = mix(vec3f(.016,.029,.019),vec3f(.048,.073,.035),tuft);
        let shade = (.48+.50*max(.0,n.y))*(.24+fibre*1.63+.46*clumps.y);
        let soft = base*shade+vec3f(.009,.015,.013)*tuft;
        let weight = smoothstep(.21,.85,cover+.27*(clumps.x-.5))*(1.-smoothstep(24.,85.,d));
        return mix(ground,soft,weight*.44);
    }

    // A soft mat in the hollows, with individual stems breaking its silhouette.
    fn bankPlant(input: Surface, ray: vec3f, distanceToEye: f32) -> vec3f {
        let p = input.world.xyz;
        let n = normalize(input.normal.xyz);
        let data = input.material;
        let sun = normalize(vec3f(-.37,.68,.65));
        if input.world.w > 13.5 {
            let soft = mix(vec3f(.017,.041,.023),vec3f(.082,.106,.039),clamp(data.x,.0,1.));
            let ambient = .49+.37*max(.0,n.y)+.36*max(.0,dot(n,sun));
            let fringe = 1.-clamp(dot(n,-ray),.0,1.);
            let light = vec3f(.036,.054,.041)*fringe*fringe;
            return (soft*(.47+.93*data.w)*ambient+light*data.w)*(1.-view.contact.y*.33);
        }
        if input.world.w > 12.5 {
            let wet = mix(vec3f(.015,.052,.026),vec3f(.127,.151,.049),data.x);
            let edge = vec3f(.068,.075,.026)*max(.0,dot(n,sun))*data.y*data.y;
            return (wet*(.21+data.y*.94)+edge)*(1.-view.contact.y*.33);
        }
        if input.world.w > 10.5 && input.world.w < 11.5 {
            let axis = abs(data.x);
            let veins = .5+.5*cos(axis*25.-data.y*41.);
            let spine = 1.-smoothstep(.0,.075,axis);
            let edge = smoothstep(.91,1.,axis);
            let wax = pow(max(.0,dot(reflect(ray,n),sun)),15.);
            let light = .51+.47*abs(dot(n,sun))+.27*data.z;
            let leaf = vec3f(.037,.069,.032)*light*(.83+.12*veins+.82*spine+.53*edge);
            return (leaf+vec3f(.14,.2,.26)*wax+vec3f(.013,.018,.024)*axis)*smoothstep(.05,.87,data.y);
        }
        let uv = bankUV(p)*select(2.51,1.56,textureDimensions(mossMap,0).x>1024u);
        let lod = clamp(log2(distanceToEye*1.1),.0,8.);
        let green = textureSampleLevel(mossMap,scanFilter,uv,lod).rgb;
        let dew = tex(p.xz*1.17+p.y*vec2f(-.71,.89));
        let micro = textureSampleLevel(mossNormal,scanFilter,uv,lod).xy-.5;
        let cool = vec3f(.018,.034,.022);
        let warm = vec3f(.065,.083,.031);
        let body = mix(cool,warm,smoothstep(.22,.82,.56*data.x+.67*green.g+.19*data.y-.22));
        let cover = smoothstep(-.17,.73,data.y);
        let shade = (.31+.69*cover)*clamp(1.+(data.z-1.)*1.77,.57,1.37);
        let facing = max(.0,dot(n,sun));
        let relief = clamp(.76+1.85*(micro.x-micro.y)+.79*green.g,.26,1.93);
        let rim = pow(1.-clamp(dot(n,-ray),.0,1.),3.);
        let pores = .64+.74*dew.g+.36*(dew.w-.5);
        let tint = body*shade*(.48+.62*facing+.24*green.g)*relief*(.25+green.g*1.4)*pores;
        let shine = smoothstep(.71,.95,dew.w)*smoothstep(.38,.66,green.g);
        let glint = vec3f(.066,.094,.112)*shine*(.19+.81*cover);
        var col = tint+vec3f(.012,.019,.016)*rim*(.17+.83*cover)+glint;
        if input.world.w > 11.5 {
            // Skylight picks out the damp upper fibres even on the shaded wall.
            let skyFacing = .44+.56*max(n.y,.0);
            let sheen = rim*(.45+.55*cover)*skyFacing;
            col = col*(.87+.34*skyFacing)+vec3f(.014,.025,.016)*cover*skyFacing*pores;
            col += vec3f(.014,.022,.019)*sheen*(.63+dew.w);
            let sprigs = textureSampleLevel(mossMap,scanFilter,uv*.53,lod).g;
            col *= .54+1.26*sprigs;
        }
        if input.world.w > 9.5 && input.world.w < 10.5 {
            let tip = smoothstep(.56,1.78,data.w);
            col = col*(.6+tip*1.18) + vec3f(.058,.071,.061)*tip*tip*(.38+.62*facing);
        }
        return col*(1.-view.contact.y*.33);
    }

    // Each atlas row contains four 1K tiles. UVs on the clumps belong to the scan.
    fn coastUV(slot: f32, uv: vec2f, lod: f32) -> vec2f {
        let row = floor(slot*.25);
        let pad = exp2(lod)*.00053;
        return (vec2f(slot-4.*row,row)+clamp(uv,vec2f(pad),vec2f(1.-pad)))*.25;
    }

    fn shoreline(input: Surface, ray: vec3f, d: f32) -> vec3f {
        let mat = input.material;
        let slot = round(mat.z);
        let leaf = slot < 3.5;
        let level = clamp(log2(d*select(.51,1.14,leaf)),.0,6.);
        let uv = coastUV(slot,mat.xy,level);
        let pigment = textureSampleLevel(coastMap,scanFilter,uv,level);
        if leaf && pigment.a < mix(.42,.24,smoothstep(2.,11.,d)) { discard; }
        let micro = textureSampleLevel(coastDetail,scanFilter,uv,level);
        let n = normalize(input.normal.xyz);
        let sun = normalize(vec3f(-.37,.68,.65));
        let wrinkle = clamp(1.+(micro.x-micro.y)*1.23,.56,1.48);
        let wet = view.contact.y;
        let light = max(.0,dot(n,sun));
        let back = max(.0,dot(ray,sun));
        let rgb = pigment.rgb;
        if leaf {
            let green = vec3f(.187,.25,.224)*rgb*rgb+vec3f(.005,.014,.009);
            let transmitted = vec3f(.021,.022,.009)*back*back;
            let edge = smoothstep(.5,.96,mat.w);
            let dew = vec3f(.017,.026,.031)*(1.-micro.b)*edge;
            let scatter = (.39+.38*light+.15*n.y)*(.26+.81*sqrt(mat.w));
            return ((green+transmitted)*scatter*wrinkle+dew)*(1.-.33*wet);
        }
        let facing = clamp(dot(n,-ray),.0,1.);
        let tint = vec3f(.216,.302,.39)*rgb*rgb;
        let sky = vec3f(.11,.145,.18)*pow(1.-facing,3.)*(1.-micro.b+.33*wet);
        let base = (.25+.75*pigment.a)*(.56+.48*light+.27*n.y)*wrinkle;
        let stone = (tint*base+sky)*(.54+.46*mat.w);
        let uvMoss = bankUV(input.world.xyz)*1.68;
        let fibres = textureSampleLevel(mossMap,scanFilter,uvMoss,level).g;
        let sheltered = smoothstep(.58,.95,n.y+fibres*.89-.37);
        return mix(stone,vec3f(.14,.21,.091)*fibres*wrinkle,sheltered*.79)*(1.-.33*wet);
    }

    @fragment
    fn shade(input: Surface) -> @location(0) vec4f {
        let p = input.world.xyz;
        let kind = input.world.w;
        if kind < -.5 {
            let direction = normalize(p);
            let air = textureSampleLevel(fogView,linearFilter,clamp(screenPoint(direction),vec2f(.001),vec2f(.999)),0.);
            let cloud = air.z*(1.-.48*view.contact.x);
            return vec4f(mix(sky(direction),vec3f(.47,.54,.61),cloud),1.);
        }
        let delta = p - view.eye.xyz;
        let d = length(delta);
        let ray = delta/max(d,.01);
        if kind > 3.5 && kind < 4.5 {
            let shine = pow(max(.0,dot(normalize(input.normal.xyz),normalize(vec3f(.33,.51,.73)))),6.);
            let rim = dot(input.normal.xy,input.normal.xy);
            let droplet = vec3f(.119,.176,.217)*(.51+input.material.z+.72*rim);
            return vec4f(droplet+vec3f(.84,.9,1.)*(shine+.32*input.material.y+.31*smoothstep(3.,16.,d)),1.);
        }
        if kind > 14.5 { return vec4f(shoreline(input,ray,d),1.); }
        if kind > 8.5 { return vec4f(bankPlant(input,ray,d),1.); }
        if kind > 7.5 { return vec4f(.021,.028,.034,1.); }
        if kind > 6.5 {
            let dirtColor = mix(vec3f(.065,.048,.035),vec3f(.031,.024,.019),view.dirt.z);
            let face = .44+.66*abs(input.normal.y)+.21*input.material.y;
            return vec4f(dirtColor*face,1.);
        }
        if kind > 4.5 { return vec4f(hull(p,ray,input.material.x),1.); }
        let uv = p.xz + p.y*vec2f(.67,1.71);
        let broad = tex(uv*.00092);
        let mid = tex(uv*.0031);
        let pattern = mix(tex(uv*.011+vec2f(.11,.42)),mid,smoothstep(340.,1100.,d));
        let grit = tex(uv*.21);
        let close = 1.-smoothstep(10.,85.,d);
        let micro = mix(pattern.r,grit.y,close);
        let dust = tex(uv*.041);
        let coarse = mix(dust,pattern,smoothstep(220.,1200.,d));
        let grains = smoothstep(.17,.57,coarse.g);
        let niches = smoothstep(.39,.75,dust.y+.29*mid.g);
        let shadeField = cloud(p.xz*.000074 + vec2f(-.08,.22));
        let shaft = 1.-smoothstep(.31,.59,shadeField);
        let n = normalize(input.normal.xyz);
        let lambert = max(0.,dot(n,normalize(vec3f(-.57,.58,.58))));
        let damp = 1.-smoothstep(.0,.44,p.y);
        let grain = (grit.w-.5)*close;
        let streak = sin(p.y*.141 + broad.r*10. + pattern.x*4.)*.5+.5;
        let crest = smoothstep(.5,.79,mid.x+.25*pattern.y);
        let strata = .23+.74*smoothstep(.15,.43,streak*.32 + mid.y*.35);
        let lit = mix(.34,1.32,shaft)*(.23+.94*lambert)*strata;
        let rockLight = (.29 + lit*1.14 + .26*crest)*(.5+.48*grains+.24*niches);
        let aspect = .47*n.y+.09*n.x+.34*pattern.x+.32*(broad.g-.47)+.25*(micro-.5);
        let runoff = .16*(1.-smoothstep(8.,56.,p.y))*smoothstep(110.,750.,d);
        let groundCover = max(.0,-input.material.w);
        let cliff = smoothstep(21.,85.,p.y)*(1.-smoothstep(.76,.965,n.y));
        let sheltered = select(.22*cliff,groundCover*.36,kind < .5);
        let moss = smoothstep(.36,.724,aspect - damp*.36 - runoff + sheltered);
        let stone = vec3f(.027,.039,.053)*(.15 + .7*broad.r + .37*streak);
        let grass = mix(vec3f(.029,.044,.024),vec3f(.096,.107,.049),smoothstep(.3,.72,pattern.x));
        var col = mix(stone,grass,moss);
        let ground = kind < .5;
        let smallRock = !ground && input.material.w < 8.;
        if kind < 1.5 && (!ground || p.y > 1.) {
            let shelf = ground && abs(p.x+692.)<55. && abs(p.z+865.)<55.;
            let closeRock = smallRock || shelf;
            let localStone = input.material.z < 0.;
            let rockScale = select(127.,select(1.62,.52,localStone),closeRock);
            let footprint = max(.001, d * 1.24 * view.forward.w / 1920.);
            let lod = clamp(log2(footprint*1024./rockScale),.0,9.);
            // Project the lava face and its cap independently. Blending coordinates
            // across a bend stretches the scan over many metres of rock.
            let capUV = select(p.xz+vec2f(.18,.31)*p.y,p.xz,localStone) / rockScale;
            let wallUV = select(vec2f(p.z+.38*p.x,p.y*1.29-.13*p.x+.071*p.z),p.zy,closeRock)/rockScale;
            let slope = 1.-smoothstep(.31,.77,abs(n.y));
            var basalt = textureSampleLevel(basaltMap,scanFilter,capUV,lod).rgb;
            var bn = textureSampleLevel(basaltNormal,scanFilter,capUV,lod).xy-.5;
            if slope > .0 {
                var rockWall = textureSampleLevel(basaltMap,scanFilter,wallUV,lod).rgb;
                var wallNormal = textureSampleLevel(basaltNormal,scanFilter,wallUV,lod).xy-.5;
                if closeRock && d < 24. {
                    let endUV = p.xy/rockScale;
                    let face = smoothstep(-.35,.35,abs(n.z)-abs(n.x))*(1.-smoothstep(15.,24.,d));
                    rockWall = mix(rockWall,textureSampleLevel(basaltMap,scanFilter,endUV,lod).rgb,face);
                    wallNormal = mix(wallNormal,textureSampleLevel(basaltNormal,scanFilter,endUV,lod).xy-.5,face);
                }
                basalt = mix(basalt,rockWall,slope);
                bn = mix(bn,wallNormal,slope);
            }
            let growthUV = select(capUV,bankUV(p)/rockScale,localStone);
            let mat = textureSampleLevel(mossMap,scanFilter,growthUV*2.7,lod+1.35).rgb;
            let mn = textureSampleLevel(mossNormal,scanFilter,growthUV*2.7,lod+1.35).xy-.5;
            let bed = .76*moss+.24*micro+.36*(mat.g-.35)+.14*(mid.x-.5)-.28*slope;
            let rawCover = smoothstep(.29,.64,bed);
            let carpet = smoothstep(.18,.78,groundCover*.81+.29*micro+.25*(coarse.g-.5));
            let growth = select(.0,carpet,ground);
            let patches = max(rawCover,growth);
            let detail = mix(bn,mn,patches);
            let change = clamp(1.+(detail.x-detail.y)*1.62,.42,1.7);
            let colony = smoothstep(.38,.64,basalt.g+.13*(grit.x-.5));
            let patina = smoothstep(.21,.62,grit.x+.19*(dust.x-.5));
            let oxide = max(.0,basalt.r-basalt.g)*smoothstep(.41,.69,micro);
            let iron = vec3f(.009,.015,.022)+vec3f(.34,.38,.42)*basalt.g*basalt.g;
            let flecks = vec3f(.054,.065,.074)*colony+vec3f(.31,.091,.013)*oxide;
            let verdant = mix(vec3f(.013,.039,.023),vec3f(.096,.117,.044),smoothstep(.26,.81,mat.g+pattern.x*.41-.1));
            let fuzz = (.66+.54*grit.y+.23*coarse.x)*(.75+.46*mid.g);
            let weathered = (iron+flecks)*(.78+.46*grit.y);
            let mottled = weathered + vec3f(.145,.172,.158)*colony*colony*(.15+grit.w)*patina;
            let dark = weathered*(.38+.36*coarse.r)+vec3f(.004,.009,.014);
            col = mix(select(dark,mottled,closeRock),verdant*fuzz*(.27+mat.g*1.51),patches)*change;
            if !closeRock && d < 96. {
                // Add a metre-scale scan to the broad strata when flying along a face.
                let sideUV = select(p.zy,p.xy,abs(n.z)>abs(n.x));
                let localUV = select(sideUV,p.xz,abs(n.y)>.68);
                let level = clamp(log2(footprint*498.),.0,8.);
                let stoneDetail = textureSampleLevel(basaltMap,scanFilter,localUV*.43,level).rgb;
                let matDetail = textureSampleLevel(mossMap,scanFilter,localUV*1.52,level+1.67).g;
                let lichen = smoothstep(.44,.67,stoneDetail.g+.14*(grit.x-.5));
                let glints = vec3f(.073,.092,.096)*lichen*(1.-patches);
                let albedo = mix(stoneDetail.g,matDetail,patches);
                let fine = col*(.42+1.53*albedo)+glints+vec3f(.007,.012,.008)*patches*matDetail;
                col = mix(fine,col,smoothstep(21.,96.,d));
            }
            if textureDimensions(coastMap,0).x > 1024u && d < 72. {
                // Pick the local geology by world position so it stays fixed while flying.
                let sideUV = select(p.zy,p.xy,abs(n.z)>abs(n.x));
                let localUV = select(sideUV,p.xz,abs(n.y)>.68);
                let level = clamp(log2(footprint*892.),.0,6.);
                let vein = tex(p.xz*.014+p.y*.021).x;
                let slot = 8.+min(3.,floor(vein*4.));
                let rockUV = coastUV(slot,fract(localUV*.83),level);
                let seamUV = coastUV(12.,fract(localUV*.55),level);
                let nextUV = coastUV(min(11.,slot+1.),fract(localUV*.83),level);
                let seam = smoothstep(.54,1.,fract(vein*4.));
                let lichen = mix(textureSampleLevel(coastMap,scanFilter,rockUV,level),textureSampleLevel(coastMap,scanFilter,nextUV,level),seam);
                let ridge = textureSampleLevel(coastMap,scanFilter,seamUV,level);
                let detailUV = mix(textureSampleLevel(coastDetail,scanFilter,rockUV,level),textureSampleLevel(coastDetail,scanFilter,nextUV,level),seam);
                let facets = textureSampleLevel(coastDetail,scanFilter,seamUV,level);
                let bare = smoothstep(.29,.82,slope+.57*(grit.x-.5)+.22);
                let colour = mix(lichen,ridge,bare);
                let normal = mix(detailUV,facets,bare);
                let grainLight = clamp(.91+(normal.x-normal.y)*1.4,.4,1.52);
                let raised = (.29+.71*colour.a)*grainLight;
                let mineral = colour.rgb*colour.rgb*vec3f(.23,.29,.34)*raised;
                let blend = (1.-smoothstep(33.,72.,d))*(1.-patches*.79);
                col = mix(col,mineral+.31*col,blend*.79);
            }
            if localStone {
                let fleckUV = bankUV(p);
                let cracks = textureSampleLevel(basaltMap,scanFilter,fleckUV*5.2,lod+.9).rgb;
                let chips = tex(fleckUV*.93);
                let moisture = smoothstep(.345,.79,cracks.g+.32*(chips.y-.5))*(.23+.77*patina);
                let scales = smoothstep(.35,.52,cracks.g+.28*(chips.g-.5))*smoothstep(.41,.56,basalt.g+.29*(chips.x-.5));
                col = col*(.54+.98*cracks.g)+vec3f(.086,.112,.123)*moisture;
                col += vec3f(.16,.199,.188)*scales*(.37+chips.w);
            }
            if !closeRock {
                let layer = p.y*.045 + p.z*.002 + p.x*.005 + broad.y*.36;
                let seam = abs(fract(layer)-.5);
                let cracks = smoothstep(.013,.109,seam+.047*(mid.x-.5));
                let relief = clamp(.68+.73*lambert+1.47*(mid.y-.5),.37,1.72);
                col *= mix(1.,relief*(.4+.6*cracks),slope);
            }
            if shelf {
                let turf = mix(vec3f(.014,.029,.015),vec3f(.067,.084,.037),dust.x);
                col = mix(col,turf*(.57+grit.y)*change,.23*(1.-smoothstep(54.,115.,d)));
            }
        }
        if ground {
            var specular = .0;
            var lightness = .0;
            if p.y < 36. {
                let terrace = tex(p.xz*vec2f(.00085,.0041)).y;
                let fineUV = p.xz*.205+tex(p.xz*.022).xy*.13;
                let pebbleUV = p.xz*.283 + vec2f(.038,.041)*dust.xy;
                let coverage = smoothstep(.41,.70,dust.x + (grit.g-.5)*.51 + .07*damp);
                let level = clamp(log2(d*.16)-.21-.38*log2(max(.05,-ray.y)),.0,9.);
                let gravelSample = textureSampleLevel(gravelMap,scanFilter,fineUV,level).r;
                let pebble = textureSampleLevel(pebbleMap,scanFilter,pebbleUV,level+.42).g;
                let gravelNoise = textureSampleLevel(gravelNormal,scanFilter,fineUV,level).xy-.5;
                let pebbleNoise = textureSampleLevel(pebbleNormal,scanFilter,pebbleUV,level+.42).xy-.5;
                let normalXY = mix(gravelNoise,pebbleNoise,coverage);
                let surfaceNormal = normalize(n + vec3f(normalXY.x,0.,-normalXY.y)*1.13);
                let daylight = max(.0,dot(surfaceNormal,normalize(vec3f(-.38,.33,.79))));
                lightness = mix(gravelSample*2.46,pebble*2.07,coverage);
                let gravel = vec3f(.034,.042,.051)*(.41+.58*pattern.z+.44*terrace)*lightness*lightness*(.48+daylight*1.49);
                specular = pow(max(.0,dot(reflect(ray,surfaceNormal),normalize(vec3f(-.18,.23,1.)))),27.);
                col = mix(gravel,col,smoothstep(1.,36.,p.y));
            }
            let sheen = pow(max(.0,dot(reflect(ray,n),normalize(vec3f(-.18,.21,1.)))),6.);
            let wet = smoothstep(.38,.79,grit.y+.18*grit.w)*close;
            let spec = sheen*wet*(.02+.11*damp);
            let distant = smoothstep(128.,390.,d);
            let border = mix(.054,.103,distant);
            let shore = input.material.x+(micro-.5)*.075+((coarse.x-.5)*.36+(broad.x-.5)*.64)*distant;
            let surf = 1.-smoothstep(-border,border,shore);
            col *= (1.-input.normal.w*.77) * (.43+.95*micro+.25*grain);
            let highland = smoothstep(12.,57.,p.y);
            let diffuseSky = highland*(.46+.33*groundCover)*(.59+.41*max(.0,n.y));
            col *= max(rockLight,diffuseSky)*(1.-input.material.y*(.62-.21*highland));
            col += highland*vec3f(.009,.015,.014)*(.49+.51*grit.y)*(.63+.45*groundCover);
            if d < 85. && highland*groundCover > .0 {
                col = distantTurf(p,n,d,col,groundCover*highland);
            }
            col += vec3f(.65,.79,.92)*(spec*.46+specular*(.025+.078*damp)*close);
            if view.contact.y > 0. && p.y < 3. {
                let pools = smoothstep(.58,.65,dust.x+.28*(grit.g-.5)+.23*(pattern.y-.5));
                let wetMud = col*.59 + vec3f(.63,.78,.92)*sheen*(pools*.156+specular*.052);
                col = mix(col,wetMud,view.contact.y*(1.-smoothstep(180.,840.,d)));
            }
            if surf > 0. {
                col = mix(col,water(p,ray,d,grit,-shore,col)+rainRing(p.xz,d)*.15,surf);
            }
            let pasture = smoothstep(.32,.68,pattern.y+.36*(dust.x-.5)+.37*(grit.g-.5));
            let verge = smoothstep(2.3,4.2,abs(p.x))*smoothstep(.14,.46,p.y)*(1.-smoothstep(7.,36.,p.y));
            col = mix(col,grass*(.34+.85*micro)*(.34+lightness*.48),max(pasture,groundCover*1.32)*verge*(.86-.48*smoothstep(115.,710.,d))*(1.-surf));
            col *= 1.-.68*input.material.z*(1.-surf);
            // The roadside hollow is separate from the glacial channels at sea level.
            if abs(p.z+131.4)<2. && abs(p.x-3.85)<1.9 {
                let baseUV = p.xz*1.28+grit.xy*.024;
                let sand = textureSampleLevel(gravelMap,scanFilter,baseUV,.0).rgb;
                let relief = textureSampleLevel(gravelNormal,scanFilter,baseUV,.0).xy-.5;
                let q = p.xz-vec2f(3.92,-131.46);
                let shoreUV = vec2f(.82*q.x+.572*q.y,-.572*q.x+.82*q.y);
                let radius = length(shoreUV*vec2f(2.33,4.35));
                let rim = radius+.55*(grit.g-.5)+.77*(sand.g-.41)+.37*(grit.x-.5);
                let waterline = 1.-smoothstep(.79,.88,rim);
                let wetBed = vec3f(.107,.136,.152)*sand.g*sand.g*clamp(1.32+relief.x-relief.y,.4,2.);
                let reflected = reflect(ray,normalize(vec3f(.019*grain,1.,.017*(grit.x-.5))));
                let bankShade = smoothstep(.0,.71,shoreUV.x+.43)*(1.-smoothstep(.0,.28,shoreUV.y));
                let pool = weather(reflected)*vec3f(.69,.86,1.)*(.06+.29*bankShade)+.18*rainRing(p.xz,d);
                let edge = 1.-smoothstep(1.07,1.84,max(abs(q.x),abs(q.y)));
                col = mix(col,mix(wetBed+vec3f(.036,.051,.064)*specular,pool,waterline),edge);
            }
            if input.material.w > .0 {
                let rockUV = p.xz*.78+vec2f(.3,.14)*p.y;
                let level = clamp(log2(d*.69),.0,9.);
                let stoneMap = textureSampleLevel(basaltMap,scanFilter,rockUV,level).rgb;
                let facets = textureSampleLevel(basaltNormal,scanFilter,rockUV,level).xy-.5;
                let stoneNormal = normalize(n+vec3f(facets.x,0.,facets.y));
                let light = max(.0,dot(stoneNormal,normalize(vec3f(-.51,.64,.59))));
                let wetEdge = pow(max(.0,reflect(ray,stoneNormal).y),5.)*.044;
                let boulder = (stoneMap*stoneMap*vec3f(.25,.29,.34)+vec3f(.017,.014,.013))*(.36+1.24*light)+wetEdge;
                col = mix(col,boulder,smoothstep(.04,.79,input.material.w+.34*(grit.x-.5)));
            }
            col = imprint(col,p,d,grit,max(surf,input.material.w));
            let local = (p.xz-view.rover.xz)*vec2f(.7,.39);
            let tracks = (abs(p.x)-1.)*3.25;
            let axles = abs(p.z-view.rover.z);
            let contact = length(vec2f(tracks,(axles-min(1.,round(axles/1.42))*1.42)*2.4));
            let shadow = smoothstep(.56,1.47,length(local+vec2f(-.11,.22)));
            col *= (.14+.86*shadow)*(.3+.7*smoothstep(.0,1.4,contact));
        } else if kind < 1.5 {
            let skySpec = pow(max(.0,reflect(ray,n).y),5.)*.036;
            let ao = mix(.36,1.,smoothstep(-.7,.45,n.y));
            col *= ao * (.53+lambert*1.13)*(.69+input.material.r*.57);
            col += skySpec*vec3f(.6,.81,1.)*(.54+micro*.8);
            if smallRock { col *= .65+.62*smoothstep(.0,.49,p.y); }
        } else if kind < 2.5 {
            let tip = smoothstep(.0,max(.16,input.material.w),p.y-input.material.x);
            let amber = (input.material.y*.62+input.material.z*.22)*smoothstep(1.7,6.,d);
            let stem = mix(vec3f(.019,.046,.021),vec3f(.124,.114,.046),amber);
            col = stem*(.17+1.14*tip)*(.62+shaft*.54+grit.x*.44);
            col += vec3f(.046,.052,.025)*tip*tip*input.material.z;
            col *= 1.-.44*view.contact.y;
        } else {
            let local = roverLocal(p,input.material.w);
            let surface = roverSurface(input,ray,d,local);
            col = deposits(surface,local,n,input.material.w,round(input.normal.w),d);
            if input.material.r>2. { col = input.material.rgb; }
        }
        let valleyHaze = mix(vec3f(.176,.244,.315) + shaft*.026,vec3f(.168,.215,.267),view.contact.y);
        let haze = mix(valleyHaze,vec3f(.102,.132,.169),view.contact.x);
        let fogUV = clamp(screenPoint(ray),vec2f(.004),vec2f(.996));
        let air = textureSampleLevel(fogView,linearFilter,fogUV,0.);
        // Interpolate inverse range across the skyline. A sky sample has zero inverse range.
        let ratio = d*air.w*.0625;
        let error = abs(ratio-1.);
        let trust = 1.-smoothstep(.032,.19,error);
        let rain = view.contact.x*smoothstep(180.,3870.,d);
        let altitude = 1.-.22*smoothstep(75.,340.,p.y);
        let extinction = exp(-pow(d*altitude*(.000142-.000035*view.contact.z),1.83)-max(.0,air.x*trust+rain*2.7));
        let beam = air.y*trust;
        // Mountains can differ from the proxy by a rocky ledge. Never fog a near rover.
        let coverage = mix(min(1.,ratio),1.,smoothstep(560.,2100.,d));
        let cloudMask = air.z*coverage*coverage*(1.-.48*view.contact.x);
        let light = shafts(ray,d);
        let litScene = mix(haze,col,extinction) + light + vec3f(.94,.89,.82)*beam;
        let veil = mix(litScene,vec3f(.475,.547,.63),cloudMask);
        // A cross product alone measures an infinite line and duplicates the halo behind the eye.
        let lamp = beaconPosition() - view.eye.xyz;
        if dot(lamp,view.forward.xyz) <= .28 || dot(lamp,ray) <= 0. {
            return vec4f(veil,1.);
        }
        let radius = length(cross(ray,lamp));
        let glow = vec3f(1.,.32,.031)*(.48*exp(-radius*7.) + .037*exp(-radius*1.6))*smoothstep(-.4,.0,d-length(lamp));
        return vec4f(veil+glow,1.);
    }
    """
