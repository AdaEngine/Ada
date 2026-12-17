// Scene-specific cloud lighting. World coordinates are relative to the lookout.
let alpineCloudsShader = """
    struct Vertex {
        @builtin(position) position: vec4f,
        @location(0) uv: vec2f,
    }
    struct View {
        inverseView: mat4x4f,
        inverseProjection: mat4x4f,
        settings: vec4f,
        horizon: vec4f,
    }
    @group(0) @binding(0) var positionImage: texture_2d<f32>;
    @group(0) @binding(1) var noiseImage: texture_3d<f32>;
    @group(0) @binding(2) var linearSampler: sampler;
    @group(0) @binding(3) var<uniform> view: View;
    @group(0) @binding(4) var cloudsImage: texture_2d<f32>;
    @group(0) @binding(5) var noiseWrite: texture_storage_3d<rgba16float, write>;

    @vertex
    fn fullscreen(@builtin(vertex_index) index: u32) -> Vertex {
        let v = array<vec2f, 3>(vec2f(-1., -1.), vec2f(3., -1.), vec2f(-1., 3.))[index];
        return Vertex(vec4f(v, 0., 1.), v * vec2f(.5, -.5) + .5);
    }

    fn hash(p: vec3u) -> f32 {
        var h = p.x * 1597334677u ^ p.y * 3812015801u ^ p.z * 2798796415u;
        h = (h ^ (h >> 16u)) * 0x7feb352du;
        h = (h ^ (h >> 15u)) * 0x846ca68bu;
        return f32((h ^ (h >> 16u)) >> 8u) / 16777216.;
    }

    fn octave(p: vec3f, size: u32, seed: u32) -> f32 {
        let scaled = p * f32(size);
        let cell = vec3u(floor(scaled));
        let f = smoothstep(vec3f(0.), vec3f(1.), fract(scaled));
        let wrap = vec3u(size - 1u);
        let offset = vec3u(seed);
        let a = mix(hash((cell & wrap) + offset), hash(((cell + vec3u(1,0,0)) & wrap) + offset), f.x);
        let b = mix(hash(((cell + vec3u(0,1,0)) & wrap) + offset), hash(((cell + vec3u(1,1,0)) & wrap) + offset), f.x);
        let c = mix(hash(((cell + vec3u(0,0,1)) & wrap) + offset), hash(((cell + vec3u(1,0,1)) & wrap) + offset), f.x);
        let d = mix(hash(((cell + vec3u(0,1,1)) & wrap) + offset), hash(((cell + 1u) & wrap) + offset), f.x);
        return mix(mix(a,b,f.y), mix(c,d,f.y), f.z);
    }

    @compute @workgroup_size(4,4,4)
    fn noise(@builtin(global_invocation_id) id: vec3u) {
        let p = (vec3f(id) + .5) / 64.;
        let n = .49*octave(p,4u,39u) + .26*octave(p,8u,73u) + .16*octave(p,16u,111u) + .09*octave(p,32u,157u);
        textureStore(noiseWrite, vec3i(id), vec4f(clamp((n-.5)*1.48+.5,0.,1.)));
    }

    fn field(p: vec3f) -> f32 {
        return textureSampleLevel(noiseImage, linearSampler, p, 0.).r;
    }

    fn cloudDensity(p: vec3f, offset: vec3f, detail: bool) -> f32 {
        // Smoothstep's vertical envelope is exactly zero outside these heights.
        if p.y <= -970. || p.y >= -38. { return 0.; }
        let q = (p + offset) * vec3f(.00044, .00123, -.00044);
        let weather = field(q*.43 + vec3f(.12,.21,.63));
        let billow = field(q);
        let upper = min(-46., -234. + (weather-.44)*660. + (billow-.46)*380.);
        let height = smoothstep(-970.,-690.,p.y)*(1.-smoothstep(upper-98.,upper+8.,p.y));
        if height <= .001 { return 0.; }
        let shape = .71*billow + .29*weather;
        var coverage = shape*.81 + .095;
        if detail {
            coverage = shape*.74 + .192*field(q*3.1+vec3f(.61,.32,.15)) + .068*field(q*9.3+vec3f(.31,.41,.81));
        }
        return smoothstep(.47,.65,coverage)*height;
    }

    fn distanceAt(uv: vec2f) -> f32 {
        let size = vec2i(textureDimensions(positionImage));
        let pixel = clamp(vec2i(uv*vec2f(size)), vec2i(0), size-1);
        let distance = length(textureLoad(positionImage, pixel, 0).xyz);
        return select(distance, 43000., distance < .001);
    }

    fn randomPixel(p: vec2f) -> f32 {
        return fract(52.9829189*fract(dot(p, vec2f(.06711056,.00583715))));
    }

    @fragment
    fn march(input: Vertex) -> @location(0) vec4f {
        let uv = input.uv;
        let distance = distanceAt(uv);
        if distance < 240. { return vec4f(0.); }
        let ndc = uv * vec2f(2.,-2.) + vec2f(-1.,1.);
        let viewFar = view.inverseProjection * vec4f(ndc, 1., 1.);
        let ray = normalize((view.inverseView * vec4f(viewFar.xyz,0.)).xyz);
        let eye = view.inverseView[3].xyz - vec3f(0.,3300.,0.);
        if ray.y >= -.00001 { return vec4f(0.); }
        let start = max(0., (-38.-eye.y)/ray.y);
        let finish = min((-1450.-eye.y)/ray.y, min(distance, 43000.));
        if start >= finish { return vec4f(0.); }
        let sun = normalize(vec3f(-.130,.047,.992));
        let angle = clamp(dot(ray,sun),0.,1.);
        let phase = .45*pow(angle,11.)+.53*pow(angle,70.);
        let wind = view.settings.x * vec3f(23.,0.,10.);
        let span = finish-start;
        let jitter = .40 + .20*randomPixel(input.position.xy);
        var transmittance = 1.;
        var light = vec3f(0.);
        for (var i = 0u; i < 44u; i++) {
            let a = f32(i)/44.;
            let b = f32(i+1u)/44.;
            let lo = mix(a,a*a,.68);
            let hi = mix(b,b*b,.68);
            let step = (hi-lo)*span;
            let t = start+mix(lo,hi,jitter)*span;
            let p = eye+ray*t;
            let density = cloudDensity(p,wind,true)*smoothstep(240.,1400.,t);
            let mist = .018*(1.-smoothstep(-575.,-275.,p.y))
                + .24*(1.-smoothstep(-700.,-555.,p.y));
            if density + mist < .004 { continue; }
            let height = clamp((p.y+920.)/850.,0.,1.);
            let ambient = mix(vec3f(.107,.126,.177),vec3f(.240,.267,.335),height);
            // Clear-air mist contributes only ambient light. The direct term's
            // smoothstep is zero here, so there is no need to trace sun rays.
            var sunlight = vec3f(0.);
            if density > .007 {
                let shadow = cloudDensity(p+sun*137.+vec3f(0.,43.,0.),wind,false)*2.1
                    + cloudDensity(p+sun*312.+vec3f(0.,106.,0.),wind,false)*1.6
                    + cloudDensity(p+sun*615.+vec3f(0.,159.,0.),wind,false)*1.2;
                let direct = exp(-shadow*1.95);
                sunlight = vec3f(1.26,.59,.237)*direct*(.35+phase)*(.42+.96*height)*smoothstep(.007,.16,density);
            }
            let distant = mix(vec3f(.35,.43,.55),vec3f(.92,.56,.31),phase*.60);
            let fogLight = mix(vec3f(.167,.188,.243),vec3f(.40,.30,.23),phase*.63);
            let source = mix(fogLight,ambient+sunlight,smoothstep(.01,.13,density));
            let scatter = mix(source,distant,1.-exp(-t*.000027));
            let extinction = 1.-exp(-step*(density+mist)*.0064*(1.-smoothstep(20000.,43000.,t)));
            light += scatter*transmittance*extinction;
            transmittance *= 1.-extinction;
            if transmittance < .009 { break; }
        }
        return vec4f(light,1.-transmittance);
    }

    @fragment
    fn resolve(input: Vertex) -> @location(0) vec4f {
        // Skip multi-tap reconstruction above the bank, including pixels near the
        // horizon whose neighbors are still well beyond the volume entry distance.
        let slopeY = dot(view.horizon.xy, input.uv) + view.horizon.z;
        if slopeY >= view.horizon.w { return vec4f(0.); }
        let depth = distanceAt(input.uv);
        if depth < 240. { return vec4f(0.); }

        let size = vec2i(textureDimensions(cloudsImage));
        let center = input.uv * vec2f(size) - .5;
        let origin = vec2i(round(center)) - 1;
        var weightSum = 0.;
        var cloud = vec4f(0.);
        for (var y = 0; y < 3; y++) {
            for (var x = 0; x < 3; x++) {
                let pixel = clamp(origin+vec2i(x,y), vec2i(0), size-1);
                let scaledUV = (vec2f(pixel)+.5)/vec2f(size);
                let reference = distanceAt(scaledUV);
                let spatial = max(vec2f(0.), vec2f(1.65) - abs(vec2f(pixel)-center));
                let weight = spatial.x * spatial.y
                    * (1.-smoothstep(max(60.,.018*depth), max(180.,.09*depth), abs(reference-depth)));
                weightSum += weight;
                cloud += weight * textureLoad(cloudsImage,pixel,0);
            }
        }
        return cloud / max(weightSum,.04);
    }
    """
