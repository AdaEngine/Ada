// Secondary views share the camera and wheel transforms of the colour pass.
let weatherShader = """
    @fragment
    fn reflectBanks(input: Surface) -> @location(0) vec4f {
        let p = input.world.xyz;
        let kind = input.world.w;
        // The water plane is never a reflector of itself.
        if p.y <= .008 || kind > 3.5 { discard; }
        let n = normalize(input.normal.xyz);
        let d = distance(p,view.eye.xyz);
        let light = max(.0,dot(n,normalize(vec3f(-.51,.64,.59))));
        let m = tex(p.xz*.013+p.y*.004);
        let moss = smoothstep(.54,.89,n.y+.61*(m.x-.5));
        var col = mix(vec3f(.021,.031,.042),vec3f(.065,.078,.033),moss)*(.42+light);
        if kind > 2.5 {
            col = input.material.rgb*(.25+.68*light+.21*max(.0,n.y));
            if input.material.r>2. { col = input.material.rgb; }
        }
        let veil = 1.-exp(-d*.00021);
        return vec4f(mix(col,vec3f(.21,.29,.37),veil)*.81,1.);
    }

    @group(0) @binding(18) var terrainField: texture_2d<f32>;

    // Beer-Lambert extinction through low cloud. Sample from the eye, including sky rays.
    fn slopeCloud(ray: vec3f, distanceToSurface: f32) -> f32 {
        let span = min(distanceToSurface,5200.);
        let eye = view.eye.xyz;
        if span < 4. || max(eye.y,eye.y+ray.y*span)<38. || min(eye.y,eye.y+ray.y*span)>1110. {
            return 0.;
        }
        let time = view.eye.w;
        var depth = .0;
        // Integrate local vapour before the long steps towards a distant slope or sky.
        let localWeight = smoothstep(25.,80.,eye.y)*(1.-smoothstep(924.,1100.,eye.y));
        let reach = min(152.,span*.35)*localWeight;
        var start = .0;
        for(var j=select(0,-2,reach > .0); j<10; j+=1) {
            let f = (f32(j)+1.)*.1;
            var stop = reach + (span-reach)*f*(1.87-.87*f);
            if j < 0 { stop = select(reach,reach*.25,j == -2); }
            let stepLength = stop-start;
            let position = eye+ray*(start+.52*stepLength);
            start = stop;
            let uv = (position.xz+vec2f(3840.,1800.))/vec2f(7680.,11520.);
            let field = textureSampleLevel(terrainField,linearFilter,clamp(uv,vec2f(.001),vec2f(.999)),0.);
            let land = dot(field.rg,vec2f(1165.71429,4.553571));
            let clearance = position.y-land;
            if clearance < -34. || clearance > 213. || land < 35. || land > 876. { continue; }
            let fall = (field.ba-vec2f(.502))*2.;
            let downhill = fall/sqrt(.047+dot(fall,fall));
            let drift = (downhill*2.7+vec2f(.84,.24))*time;
            let q = position.xz-drift;
            let height = position.y+time*1.17;
            let body = tex(q*vec2f(.000235,.000092)+height*vec2f(.00047,-.00025));
            let detail = tex(q*vec2f(.00052,.00029)+height*vec2f(-.00087,.00051)+.018*body.xy);
            let eddy = .52*body.x+.28*body.z+.20*detail.x+.074*(detail.y-.5);
            let cover = smoothstep(.39,.73,eddy);
            let lift = 54.+(body.x-.5)*65.+(detail.z-.5)*26.;
            let thickness = 72.+41.*cover;
            let envelope = 1.-smoothstep(.0,thickness,abs(clearance-lift));
            let belt = smoothstep(32.,134.,land)*(1.-smoothstep(545.,851.,land));
            let contour = position.y + (body.x-.5)*232. + (detail.x-.5)*131.;
            let rib = min(abs(contour-197.),abs(contour-453.)*.73);
            let broken = .09+.91*(1.-smoothstep(8.,93.,rib));
            depth += envelope*cover*belt*broken*min(174.,stepLength)*.0031;
        }
        return 1.-exp(-depth);
    }

    @fragment
    fn valleyFog(input: Surface) -> @location(0) vec4f {
        if input.world.w < -.5 {
            return vec4f(0.,0.,slopeCloud(normalize(input.world.xyz),60000.),.0);
        }
        let p = input.world.xyz;
        let offset = p-view.eye.xyz;
        let d = length(offset);
        let ray = offset/max(d,.01);
        let wind = vec2f(-.0014,0.)*view.eye.w;
        let sun = pow(max(.0,dot(ray,normalize(vec3f(-.19,.166,1.)))),15.);
        let cap = min(3600.,d);
        let base = p-ray*cap;
        var mist = .0;
        var beam = .0;
        let jitter = tex(p.xz*.00072+wind).g*.45;
        for(var i=0; i<6; i+=1) {
            let t = (f32(i)+.29+jitter)/6.;
            let samplePoint = base + ray*(t*cap);
            let density = tex(samplePoint.xz*vec2f(.00038,.0017)+wind);
            let terrain = mix(max(.0,view.eye.y-36.),p.y,t);
            let clearance = max(.0,samplePoint.y-terrain);
            let blanket = exp(-clearance*.021)*exp(-max(.0,samplePoint.y-110.)*.006);
            let patch = smoothstep(.405,.734,density.x+.16*(density.y-.5));
            let sunPath = samplePoint.xz+vec2f(-.19,1.)*(800.-samplePoint.y)*1.6;
            let opening = 1.-smoothstep(.33,.63,cloud(sunPath*.000074+vec2f(-.08,.22)));
            mist += patch*blanket*(.72+.48*opening);
            beam += opening*(.38+.62*blanket);
        }
        let fog = mist*(.25/6.)*(1.-exp(-cap*.0023));
        let detail = tex(p.xz*vec2f(.00038,.0017)+wind);
        let bank = smoothstep(.40,.69,detail.x)*smoothstep(24.,150.,d)*(1.-smoothstep(.0,18.,p.y))*(1.-smoothstep(8.,82.,view.eye.y));
        let glow = sun * beam * smoothstep(450.,3400.,d)*(.14/6.);
        let squall = view.contact.x * smoothstep(60.,2850.,d);
        let curtain = tex(vec2f(ray.x-ray.y*.16,ray.y*.09)+wind).x;
        let fluff = slopeCloud(ray,d);
        return vec4f(fog+bank*.123+squall*.42*(curtain-.5),glow*(1.-squall),fluff,16./max(.1,d));
    }

    @vertex
    fn rainVertex(@location(0) point: vec4f, @location(1) normal: vec4f, @location(2) material: vec4f) -> Surface {
        let extent = vec3f(32.,18.,32.);
        let wind = vec3f(-3.7,-16.,1.);
        let offset = fract(material.xyz+(wind*view.eye.w-view.eye.xyz)/extent)-.5;
        let depth = dot(offset*extent,view.forward.xyz);
        let width = max(.003,depth*.00074);
        let delta = offset*extent + view.right.xyz*point.x*width - wind*point.y*(.006+.009*material.w);
        let z = dot(delta,view.forward.xyz);
        let lens = view.forward.w;
        let clip = vec4f(dot(delta,view.right.xyz)/(view.right.w*lens),dot(delta,view.up.xyz)/lens,z-.28,z);
        let edge = max(abs(offset.x),max(abs(offset.y),abs(offset.z)));
        let fade = smoothstep(.7,3.8,z)*(1.-smoothstep(.38,.5,edge));
        let strength = fade*view.contact.x*(.06+.13*material.w);
        return Surface(clip,point,normal,vec4f(strength,0.,0.,0.));
    }

    @fragment
    fn rainFragment(input: Surface) -> @location(0) vec4f {
        let uv = input.world.xy;
        let alpha = input.material.x*(1.-abs(uv.x))*4.*uv.y*(1.-uv.y);
        return vec4f(.5,.62,.74,alpha);
    }
    """
