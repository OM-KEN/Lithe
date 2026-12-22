#include <metal_stdlib>
using namespace metal;

struct AnimationUniforms {
    float4 viewport; // width, height, elapsed, head x / width
    float4 phase; // opening, finish, fog scene time, dark appearance
    float4 reveal; // origin x/y, eased reveal amount, reveal age (-1 before hover)
    float4 cursor; // lagged cursor x/y, previous cursor x/y
    float4 options; // reduce motion, entrance opacity, seed, unused
};

struct AnimationVertex { float4 position [[position]]; float2 uv; };

vertex AnimationVertex compressionVertex(uint id [[vertex_id]]) {
    const float2 vertices[] = {float2(-1, -1), float2(3, -1), float2(-1, 3)};
    float2 p = vertices[id];
    return {float4(p, 0, 1), float2(p.x * .5 + .5, .5 - p.y * .5)};
}

float ease(float x) { x = saturate(x); return x*x*(3-2*x); }
float gaussian(float x) { return exp(-x*x); }
float hash21(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
float noise(float2 p) {
    float2 i = floor(p), f = fract(p); f = f*f*(3-2*f);
    return mix(mix(hash21(i), hash21(i+float2(1,0)), f.x),
               mix(hash21(i+float2(0,1)), hash21(i+1), f.x), f.y);
}

constant int fiberIDs[] = {0,1,2,3,7,8};
constant float origins[] = {-104,78,-55,108,-82,31,58,-24,2};
constant float delays[] = {0,.08,.17,.28,.4,.54,.7,.87,1.05};
constant float wavelengths[] = {49,67,43,76,57,63,82,54,71};
constant float phases[] = {.3,2.2,4.4,1.3,5.5,3.4,2.8,4.9,.9};
constant float amplitudes[] = {14,22,17,25,19,21,16,23,18};
constant float thicknesses[] = {8,3.5,5.8,9,4,6.8,2.8,4.8,3.3};
constant float3 colors[] = {
    float3(10,154,255),float3(171,221,250),float3(61,183,249),
    float3(0,201,240),float3(215,236,248),float3(0,175,222),
    float3(129,207,249),float3(46,151,244),float3(10,216,235)
};

float fiberY(float x, int i, float front, float elapsed, float merge, float height, float motion) {
    float q = saturate(1-(front-x)/max(front+110,100.0));
    float age = max(0.0, elapsed*3.4166667-delays[i]);
    float headMerge = .55+.45*ease(age/(2.05-delays[i]));
    float lane = origins[i]*(height/280)*(1-.32*(1-exp(-age/1.7)))*(1-merge);
    float spread = (.035+.52*ease((elapsed*1.2-1.5)/3.5))*(1-.965*merge);
    float wave = sin(x/wavelengths[i]-motion*(2.7+i*.17)+phases[i])*amplitudes[i]*1.61
        +sin(x/(97+i*7)-motion*1.18+phases[i]*1.7)*7*1.61;
    return height*.5-12+(lane+wave*spread)*(1-ease(q)*headMerge)
        +sin(x/110-motion*1.25)*3*merge*(1-ease(q));
}

float3 sun(float2 delta, float time, float size, float strength, bool merged) {
    float2 p = delta/max(.1,size);
    float angle = atan2(p.y,p.x), r2 = dot(p,p);
    float shape = merged ? 1+.22*sin(angle*3+.7)+.13*sin(angle*7-1.3) : 1;
    float core = 24*exp(-(p.x*p.x/7+p.y*p.y/3)/(shape*shape))
        +2.4*exp(-(p.x*p.x/44+p.y*p.y/22)/(shape*shape));
    float near = .30*exp(-(p.x*p.x/460+p.y*p.y/190)/(shape*shape));
    float far = .07/pow(1+r2/480,1.6)*exp(-r2/4200);
    float pulse = .82+.18*noise(float2(time*.8,7.13));
    float3 energy = core+near*float3(.57,.76,1)+far*float3(.52,.65,1);
    if(merged) {
        const float angles[] = {.29,1.02,1.77,2.42,3.36,4.25,5.48};
        const float lengths[] = {54,34,65,43,74,45,59};
        for(int i=0;i<7;i++) {
            float n = noise(float2(time*(.6+i*.037),i*5.13));
            float a = angles[i]+(noise(float2(time*.47,i*3.7+12))-.5)*.32;
            float forward = dot(p,float2(cos(a),sin(a)));
            float side = dot(p,float2(-sin(a),cos(a)));
            float length = lengths[i]*(.65+.8*n);
            float ray = exp(-max(0.0,forward)/max(1.0,length*.55))
                *gaussian(side/(1.2+max(0.0,forward)*.035))
                *ease(forward/2)*pow(saturate(1-forward/length),2.0);
            energy += ray*(.55+.45*n)*pulse*float3(1,.97,.87);
        }
        energy *= 2.2*(1+.65*pulse);
    }
    float edge = 1-ease((length(p/float2(122,90))-.1)/.9);
    return pow(1-exp(-energy),float3(1/2.2))*edge*strength;
}

fragment half4 compressionFragment(AnimationVertex in [[stage_in]],
                                   constant AnimationUniforms &u [[buffer(0)]]) {
    float2 dimensions = u.viewport.xy, p = in.uv*dimensions;
    float elapsed = u.viewport.z, motion = u.options.x > .5 ? 0 : elapsed;
    float front = u.viewport.w*dimensions.x;
    float fogTime = u.phase.z, expansion = saturate(fogTime/.62);
    bool dark = u.phase.w > .5;
    float3 background = dark ? float3(16,20,31)/255 : float3(241,244,250)/255;
    float3 rgb = background;
    float cover = ease((fogTime-.34)/.28);
    float merge = .35*ease(u.phase.x)+.65*ease((u.phase.y-.64)/.32);
    float thinning = 1-ease((max(0.0,u.phase.y-.96)*.5+fogTime)/.29);
    float joined = ease((elapsed*3.4166667-.25)/1.8);
    float2 head = float2(front,dimensions.y*.5-12);
    if(cover<1 && thinning>.001) {
        float3 fibers = 0;
        for(int slot=0;slot<6;slot++) {
            int i = fiberIDs[slot];
            float born = ease((elapsed*3.4166667-delays[i])/.18);
            float lineFront = front-delays[i]*52*(1-ease(u.phase.x));
            float cy = fiberY(p.x,i,lineFront,elapsed,merge,dimensions.y,motion);
            float q = saturate((p.x+20)/max(1.0,lineFront+20));
            float radius = thicknesses[i]*thinning*1.45*(.48+.52*sin(q*M_PI_F));
            float v = (p.y-cy)/max(.02,radius);
            float ridge = -.30+.22*sin(q*4.8+i*.9)+.08*sin(motion*.65+q*3);
            float d = v-ridge;
            float footprint = max(.005,fwidth(v)*.5);
            float crestWidth = length(float2(.12,footprint));
            float blueWidth = length(float2(.14,footprint)), warmWidth = length(float2(.17,footprint));
            float packet = pow(.5+.5*cos((p.x-motion*(106+i*7))/(118+i*7)*M_PI_F*2+i*1.7),5.0);
            float energy = (.38+.62*ease(q))*(.76+packet*.62)*1.4;
            float reflection = (.56+.44*sin(q*M_PI_F))*1.02;
            float3 light = .36*gaussian((v+.04)/.58)*(colors[i]/255*.65+.35)
                +.52*gaussian(d/.36)*reflection*float3(.65,.83,1)
                +1.45*(.12/crestWidth)*gaussian(d/crestWidth)*reflection*float3(1,.985,.94)
                +.75*(.14/blueWidth)*gaussian((d+.22)/blueWidth)*reflection*float3(.10,.69,1)
                +.38*(.17/warmWidth)*gaussian((d-.20)/warmWidth)*reflection*float3(1,.59,.22)
                +.12*gaussian((v-.60)/.15)*float3(.54,.80,1);
            float coverage = born*(1-ease((p.x-lineFront)/2))*min(1.0,radius);
            float3 fiber = (1-exp(-light*energy))*coverage;
            float nearHead = ease((p.x-lineFront+90)/90);
            fiber += exp(-pow((p.y-cy)/(12+thicknesses[i]),2.0))*pow(nearHead,4.0)
                *colors[i]/255*.12*coverage;
            fibers = 1-(1-fibers)*(1-saturate(fiber));
            if(joined<1) {
                float hy = fiberY(lineFront,i,lineFront,elapsed,merge,dimensions.y,motion);
                float3 lightHead = sun(p-float2(lineFront,hy),motion,.58,.78*born*(1-joined),false);
                rgb = 1-(1-rgb)*(1-lightHead);
            }
        }
        rgb = dark ? 1-(1-rgb)*(1-fibers*(1-cover)) : mix(rgb,fibers*.69,saturate(max(fibers.r,max(fibers.g,fibers.b)))*(1-cover));
    }
    if(fogTime>0) {
        float ft = u.options.x>.5 ? 0 : fogTime;
        float2 uv = in.uv;
        float warp = noise(uv*3+float2(ft*.11,-ft*.09));
        float billow = noise(uv*4+warp*float2(.8,.6)+float2(-ft*.16,ft*.11));
        float detail = noise(uv*9+float2(ft*.13,-ft*.07));
        float2 delta = uv-float2(354.0/360,.5-12/dimensions.y);
        float distance = abs(delta.x)*.96+abs(delta.y)*.46+(billow-.5)*.30+sin(uv.y*13+uv.x*4)*.05;
        float advance = 1.65*(.4*expansion+.6*expansion*expansion);
        float density = ease((advance+.09-distance)/.30)*ease(fogTime/.10);
        float cloud = .72*billow+.28*detail, ridge = 1-abs(cloud*2-1);
        float settled = max(0.0,ft-.62), breathAmount = u.options.x>.5 ? 0 : ease(settled/.7);
        float breathPhase = settled*M_PI_F*2/3.8;
        float breath = sin(breathPhase)*.075*breathAmount;
        float sourceDistance = length(delta*float2(sqrt(1.1),sqrt(1.7)));
        float radiance = saturate(exp(-sourceDistance/(.065+(.50+breath)*expansion*expansion))*(.99+breath*.4));
        float light = saturate(.30+ridge*.20+radiance*.50+breath+sin(breathPhase-sourceDistance*1.6)*.055*breathAmount);
        float3 base = (dark ? float3(126,148,174) : float3(165,185,205))+light*float3(49,42,34);
        float3 fog = mix(base,float3(250+5*radiance*radiance,253,255-13*radiance*radiance),radiance)/255;
        float edgeStrength = 1.4*ease(expansion/.10)*(1-ease((expansion-.65)/.35));
        float edge = (distance-advance+.06)/.27;
        float glow = (1-exp(-(3.2*gaussian(edge/sqrt(.32))+1.1*gaussian(edge/sqrt(1.8)))*(.55+.45*billow)*edgeStrength))*ease(density/.24);
        fog = mix(fog,float3(250,253,255)/255,glow);
        rgb = mix(rgb,fog,max(cover,density*(.84+cloud*.12)));
    }
    float spread = .25*expansion+.75*expansion*expansion;
    float headFade = 1-ease((fogTime-.14)/.56);
    if(joined>0 && headFade>0) {
        float3 highlight = sun(p-head,motion,1.68*(.55+.45*joined)*(1+3.2*spread),headFade*joined,true);
        rgb = 1-(1-rgb)*(1-highlight);
    }
    float alpha = u.options.y;
    if(u.reveal.w>=0) {
        float amount = u.reveal.z;
        float2 origin = u.reveal.xy*dimensions;
        float farthest = length(max(origin,dimensions-origin));
        float curl = (noise(in.uv*4+float2(motion*.13,-motion*.09))-.5)*54;
        float reach = -80+amount*(farthest+170);
        float edge = (length(p-origin)+curl-reach)/80;
        float mask = ease(edge+.5)*(1-ease((amount-.94)/.06));
        float age = u.reveal.w, fade = ease((age-.0945)/.34425);
        float pulse = ease(age/.055)*(1-fade)/(1+.9*fade);
        float scattering = 3.2*gaussian(edge/sqrt(.32))+1.1*gaussian(edge/sqrt(1.8));
        float glow = 1-exp(-scattering*pulse);
        float2 a = u.cursor.xy*dimensions,b = u.cursor.zw*dimensions,ab=b-a;
        float distance = length(p-a-ab*saturate(dot(p-a,ab)/max(.001,dot(ab,ab))));
        glow = max(glow,.09*exp(-distance*distance/72)*pulse);
        float combined = glow+mask*(1-glow);
        rgb = combined>0 ? (rgb*mask*(1-glow)+float3(.96,.985,1)*glow)/combined : 0;
        alpha *= combined;
    }
    return half4(half3(saturate(rgb)*alpha),half(alpha));
}
