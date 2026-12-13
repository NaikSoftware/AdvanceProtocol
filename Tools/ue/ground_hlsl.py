"""HLSL for the landscape material's fields and roads (Custom nodes in M_RiverLandscape).

A port of the parts of Godot's ground.gdshader that River shows (porting spec, docs/art-direction
in the Godot repo): the meadow and plough macro sampling, the road course with its junction
fillets, asphalt and dirt-track surfaces, rut and asphalt puddles. Positions: p in board tiles
(8 m, Godot's own unit, so every noise frequency below is Godot's), m in metres.

Custom nodes cannot declare free functions; the helpers live in a local struct (a known Custom-node
idiom: the struct is declared inside the generated function body).
"""

PRELUDE = r"""
struct GN {
    float hash12(float2 p) {
        float3 p3 = frac(p.xyx * 0.1031);
        p3 += dot(p3, p3.yzx + 33.33);
        return frac((p3.x + p3.y) * p3.z);
    }
    float vn(float2 p) {
        float2 i = floor(p);
        float2 f = frac(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        float a = hash12(i), b = hash12(i + float2(1, 0)), c = hash12(i + float2(0, 1)), d = hash12(i + float2(1, 1));
        return lerp(lerp(a, b, u.x), lerp(c, d, u.x), u.y);
    }
    float fbm(float2 p) {
        return 0.5 * vn(p) + 0.3 * vn(p * 2.03 + 17.1) + 0.2 * vn(p * 4.01 + 31.7);
    }
    float sstep(float a, float b, float x) { return smoothstep(a, b, x); }
    float lum(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }
    // Triangle-grid ("hex") tiling: every vertex of the grid takes its own rotation and offset,
    // three samples blend by barycentric weight with the variance kept (Godot sample_layer).
    // aligned = 1 turns only by 0/180 degrees, so furrows stay parallel.
    float4 hex(Texture2D T0, SamplerState S0, Texture2D T1, SamplerState S1, float2 uv, float aligned, float salt) {
        float2 dx = ddx(uv), dy = ddy(uv);
        float2 st = float2(uv.x - uv.y * 0.5773503, uv.y * 1.1547005) * 1.3;
        float2 b = floor(st);
        float2 f = frac(st);
        float2 v0, v1, v2;
        float3 w;
        if (f.x + f.y < 1.0) { v0 = b; v1 = b + float2(1, 0); v2 = b + float2(0, 1); w = float3(1.0 - f.x - f.y, f.x, f.y); }
        else { v0 = b + 1.0; v1 = b + float2(1, 0); v2 = b + float2(0, 1); w = float3(f.x + f.y - 1.0, 1.0 - f.y, 1.0 - f.x); }
        w = w * w * w;
        w /= dot(w, float3(1, 1, 1));
        float4 m0 = T0.SampleLevel(S0, float2(0.5, 0.5), 12.0);
        float4 m1 = T1.SampleLevel(S1, float2(0.5, 0.5), 12.0);
        float4 acc = 0;
        float4 mean = 0;
        for (int i = 0; i < 3; i++) {
            float2 v = i == 0 ? v0 : (i == 1 ? v1 : v2);
            float h1 = hash12(v + salt), h2 = hash12(v + salt + 19.19), h3 = hash12(v + salt + 37.7);
            float ang = aligned > 0.5 ? (h1 < 0.5 ? 0.0 : 3.14159265) : h1 * 6.2831853;
            float c = cos(ang), s = sin(ang);
            float2x2 R = float2x2(c, -s, s, c);
            float2 q = mul(R, uv) + float2(h2, h3) * 7.0;
            float4 s0 = T0.SampleGrad(S0, q, mul(R, dx), mul(R, dy));
            float4 s1 = T1.SampleGrad(S1, q, mul(R, dx), mul(R, dy));
            bool use1 = h3 > 0.5;
            acc += w[i] * (use1 ? s1 : s0);
            mean += w[i] * (use1 ? m1 : m0);
        }
        return mean + (acc - mean) * rsqrt(dot(w, w));
    }
};
GN Gn;
"""

# Meadow (all field-like layers): Godot field_albedo_0/1 at 12 m, hex-tiled, plus fine
# multi-scale tone variation (2-20 m) instead of the 60 m aerial "stain" macro.
# In: WP (world XY cm), F0/F1 (texture objects), RepeatM, Tint (float3), VarAmt.
# Out: rgb linear albedo, a = height (texture alpha).
FIELD_HLSL = PRELUDE + r"""
float2 m = WP / 100.0;
float2 p = WP / 800.0;
float4 s = Gn.hex(F0, F0Sampler, F1, F1Sampler, m / RepeatM, 0.0, 3.0);
float3 c = s.rgb * Tint;
// Close-range straw and blade detail (Godot's field detail, 2 m), as a luminance ratio.
float3 fd = FD.SampleGrad(FDSampler, m / 2.0, ddx(m / 2.0), ddy(m / 2.0)).rgb;
float fdm = Gn.lum(FD.SampleLevel(FDSampler, float2(0.5, 0.5), 12.0).rgb);
c *= lerp(1.0, clamp(Gn.lum(fd) / max(fdm, 1e-3), 0.4, 1.8), DetailAmt);
// Tone: 20 m drifts toward ochre or olive, 6-9 m lighter/darker, 2-3 m mottling. Soft, all of
// them under +-10 %: Godot's meadow has no patch darker than its tussock shadows.
float ochre = Gn.fbm(p * 0.4 + 5.0) - 0.5;
c *= lerp(float3(1, 1, 1), float3(1.07, 1.0, 0.86), saturate(ochre * 2.0 * VarAmt));
c *= lerp(float3(1, 1, 1), float3(0.94, 1.0, 1.04), saturate(-ochre * 2.0 * VarAmt));
c *= 1.0 + VarAmt * (0.16 * (Gn.fbm(p * 1.1 + 11.0) - 0.5) + 0.10 * (Gn.vn(p * 3.3 + 7.0) - 0.5));
// The variance-keeping blend can push alpha below 0 where the scan's height is ~0; the layer
// blend raises (h + 0.1) to HeightContrast, and pow() of a negative is NaN: those pixels came
// out as white blobs with a dark TSR ring, "stones" on the meadow.
return float4(max(c, 0.0), saturate(s.a));
"""

# Plough, roads, puddles. Sel = 0 -> (albedo rgb, roughness); Sel = 1 -> (water, road
# coverage, plough coverage, asphalt share of the road). Both nodes run the same code; Sel is a
# constant, so the compiler drops the other half.
# In: WP (cm), RF (road field float4), PC (plough cell float4), Ground (float3, already wet),
#     GRough, Asph (road macro float4 @30 m), Dirt (dirt macro float4 @20 m), PT (plough texture
#     object), Wet, Bank (0..1, no water there), params below.
GROUND_HLSL = PRELUDE + r"""
float2 m = WP / 100.0;
float2 p = WP / 800.0;
float wetk = saturate(Wet / 0.55);
float3 alb = Ground;
float rough = GRough;
float water = 0.0;

// ---------------- plough: straight-edged rectangle, furrows along the long side
float sd = RF.a * 8.0 - 4.0;
float aa = max(fwidth(sd), 0.03);
float pcov = smoothstep(-aa, aa, sd) * step(0.5, PC.a);
if (pcov > 0.0) {
    float2 pu = (PC.r > 0.5 ? m.yx : m.xy) / 12.0 + PC.g * 13.0;
    float4 ps = Gn.hex(PT, PTSampler, PT, PTSampler, pu, 1.0, 11.0 + PC.g * 50.0);
    float3 pa = ps.rgb * PloughTint * lerp(1.0, 0.72, wetk);
    // A few small puddles lie in the furrow troughs (low texture height), never broad sheets.
    float trough = 1.0 - smoothstep(0.18, 0.34, ps.a);
    float sparse = smoothstep(0.84, 0.9, Gn.fbm(p * 1.7 + 71.0));   // far fewer (owner: fields)
    float fp = trough * sparse * wetk * FieldPuddle * (1.0 - Bank);
    alb = lerp(alb, pa, pcov);
    rough = lerp(rough, lerp(0.92, 0.8, wetk), pcov);
    water = max(water, fp * pcov);
}

// ---------------- roads
float da = RF.r * 16.0;            // to the asphalt centre line, m
float dd = RF.g * 16.0;            // to the dirt-track centre line, m
float jn = saturate(RF.b * 2.0 - 1.0);   // junction proximity (gen_ground_fields: B = 0.5 + jn/2 ...)
float endk = saturate(RF.b * 2.0);        // ... - (1 - endk)/2: 1 on a track, 0 past its dead end
// Asphalt edge: half-width 2.3 m with WIDTH_VAR 0.1 and WIDTH_FINE 0.03, edge noise +-0.08 m.
float ha = 2.3 * (1.0 + 0.2 * (Gn.fbm(p * 0.27 + 3.0) - 0.5) + 0.06 * (Gn.vn(p * 3.0 + 1.0) - 0.5));
float ea = da - ha + 0.16 * (Gn.fbm(p * 9.0 + 2.0) - 0.5);
// Worn stretches of the side edge (~1 in 4, 2-4 m long): the edge breaks into teeth 0.1-0.3 m
// deep, the way Godot cuts a true asphalt end, only shallower. Elsewhere the edge stays clean.
float worn = smoothstep(0.6, 0.78, Gn.vn(p * 2.6 + 91.0)) * EdgeWear;
// Junction mouth: where a dirt track meets the asphalt (track line within ~2.6 m, node near) the
// asphalt edge is crumbled, Godot's true-end teeth (0.2-0.7 m), not the shallow side wear.
float mouth_k = smoothstep(0.25, 0.7, jn) * (1.0 - smoothstep(1.6, 2.8, dd)) * endk;
worn = max(worn, mouth_k);
float tooth = lerp(lerp(0.1, 0.3, Gn.vn(p * 1.3 + 9.0)), lerp(0.2, 0.7, Gn.vn(p * 1.3 + 9.0)), mouth_k);
float jag = tooth * (2.0 * (Gn.vn(p * 7.0 + 71.0) - 0.5) + (Gn.vn(p * 17.0 + 5.0) - 0.5)) + 0.12 * (Gn.vn(p * 40.0 + 3.0) - 0.5);
ea += jag * worn * (1.0 - smoothstep(0.3, 0.8, abs(ea)));
// Dirt edge: +-0.3 m, grass bites 0.3-0.8 m deep every 1-3 m (world noise; Godot runs it along u).
float bite = smoothstep(0.55, 0.85, Gn.vn(p * 4.4 + 7.0));
float ed = dd - 1.35 + 0.6 * (Gn.fbm(p * 2.2 + 5.0) - 0.5) + bite * 0.6 * (1.0 - jn);
// A dead end narrows into the grass over its last 5 m (the field runs the line on past the
// end) instead of stopping in a round cap that the ruts would follow.
ed += (1.0 - endk) * (1.6 + 0.8 * Gn.vn(p * 3.0 + 3.0));
// Junction fillet: smooth union of the two edges with radius CLOSE_M (7 m) at a node, so inner
// corners are arcs. Godot does it with a morphological closing; smin gives the same arc.
// Circular smooth union: an exact arc of radius k tangent to both edges (a 90 degree corner is
// cut 0.41 k deep), the flare Godot's closing gives. The polynomial smin cut only k/4.
float k = max(CloseM * jn, 1e-3);
float eu = max(k, min(ea, ed)) - length(max(float2(k - ea, k - ed), 0.0));
eu = min(eu, min(ea, ed));
eu += 0.35 * (Gn.vn(p * 3.1 + 77.0) - 0.5) * jn;   // the flare's grass edge is ragged, not a drawn arc
// Paved share: asphalt keeps its own edge through the junction ("dirt from the asphalt's edge, no
// asphalt tongue into the branch"); at a node the boundary is irregular over ~1 m.
float a_hard = 1.0 - smoothstep(-0.12, 0.12, ea);
float a_soft = 1.0 - smoothstep(-0.6, 0.6, ea);
float g_irr = smoothstep(0.3, 0.7, (1.0 - a_soft) + 0.3 * (Gn.vn(p * 2.0 + 29.0) - 0.5) + 0.15 * (Gn.vn(p * 7.0 + 41.0) - 0.5));
float dirt_k = lerp(1.0 - a_hard, g_irr, smoothstep(0.0, 0.3, jn));
float soft = lerp(0.15, 0.37, dirt_k);
float rcov = 1.0 - smoothstep(-soft, soft, lerp(ea, eu, dirt_k));
rcov = max(rcov, a_hard);
rcov *= 1.0 - Bank;

float3 road_alb = alb;
float road_rough = rough;
float road_spec = 0.5;
float road_water = 0.0;
if (rcov > 0.0 || min(ea, ed) < 1.6) {
    // ---- asphalt
    float la = Gn.lum(Asph.rgb);
    float3 asph = la * 0.8 * AsphaltTint;
    float2 uv2 = m;
    float pat1 = Gn.fbm(uv2 * 0.3 * float2(1, 1) + float2(0, 31));
    float pat2 = Gn.fbm(uv2 * float2(0.2, 0.25) + float2(0, 47));
    asph *= lerp(1.0, 0.8, smoothstep(0.6, 0.64, pat1));
    asph *= lerp(1.0, 1.1, smoothstep(0.58, 0.62, pat2));
    float crack = 1.0 - smoothstep(0.0, 0.025, abs(Gn.vn(p * 3.0 + 5.0) - 0.5));
    asph *= 1.0 - 0.18 * crack;
    float crack_s = crack;
    asph *= lerp(0.75, 0.45, wetk) * lerp(1.0, 0.75, wetk) * AsphaltScale;
    // No wheel strips: any band along the lanes (albedo, roughness or puddle bias) read as two
    // dark ruts on the asphalt at game zoom (owner). Uniform worn wet asphalt instead: broad darker
    // wet patches (3-10 m) and a fine roughness mottle, in world space so nothing follows the lane.
    float wetpatch = smoothstep(0.45, 0.8, Gn.fbm(p * 0.9 + 83.0) + 0.25 * (Gn.vn(p * 4.0 + 7.0) - 0.5));
    asph *= lerp(1.0, 0.82, wetpatch * wetk);
    float asph_rough = lerp(0.72, 0.38, wetk) - 0.06 * wetpatch * wetk + 0.08 * (Gn.vn(p * 11.0 + 3.0) - 0.5);
    // Most of wet asphalt's brightness here is its sky reflection, not its albedo (~0.01), so
    // albedo mottling alone does not show: the patches, cracks and the 2-4 m wear mottle also
    // scale the specular, as darker wet patches read in Godot.
    float mott = Gn.fbm(m * 0.45 + 7.0) + 0.3 * (Gn.vn(m * 2.5 + 1.0) - 0.5);
    float asph_spec = 0.5 * lerp(1.0, 0.65, wetpatch) * lerp(0.85, 1.12, smoothstep(0.3, 0.7, mott));
    // Asphalt puddles: grouped (~27 m), long dry stretches between, favouring the wheel strips.
    float pcl = smoothstep(0.45, 0.62, Gn.fbm(p * 0.3 + 17.0));
    // No wheel bias (Godot +0.18 wheel): lined up along the lanes it drew the two rut bands.
    float pf = Gn.fbm(p * 2.0 + 61.0) + 0.15 * (Gn.fbm(p * 6.0 + 3.0) - 0.5) + 0.07 * (Gn.vn(p * 14.0) - 0.5)
             + 0.04 * (Gn.vn(m * 3.0 + 5.0) - 0.5) - 0.15 * (1.0 - pcl);
    // Feathered over ~0.5 m: a hard 0.16 ramp made cut-out ovals.
    float apud = smoothstep(AsphPudLo, AsphPudLo + 0.22, pf) * wetk * RoadPuddle * (1.0 - smoothstep(-0.5, -0.1, ea));
    float arim = smoothstep(AsphPudLo - 0.12, AsphPudLo + 0.06, pf) * wetk;
    asph *= lerp(1.0, 0.8, arim);
    // Gravel shoulder ~0.1 m outside the edge: darker than the grass, never a light strip.
    float3 gravel = la * 1.3 * float3(1.02, 1.0, 0.95) * (0.75 + 0.5 * Gn.vn(p * 45.0)) * float3(0.62, 0.60, 0.57)
                  * (0.7 + 0.6 * Gn.vn(p * 20.0)) * lerp(float3(1, 1, 1), float3(0.9, 0.9, 0.88), wetk) * AsphaltScale * 1.4;
    float shoulder = smoothstep(0.0, 0.03, ea) * (1.0 - smoothstep(0.09, 0.14, ea + 0.02 * (Gn.vn(p * 30.0) - 0.5))) * (1.0 - dirt_k * smoothstep(0.0, 0.3, jn));

    // ---- dirt track
    // Ruts run on to the asphalt's edge; only the fillet beside the track (off its 2.7 m) is
    // thinned to ~40 % soil, as in Godot.
    float straight = 1.0 - smoothstep(0.6, 0.95, jn) * smoothstep(1.1, 1.8, dd);
    float wob = 0.06 * (Gn.vn(p * 2.0 + 13.0) - 0.5) * 2.0;
    float track = abs(dd - 0.83 - wob);
    float rut = (1.0 - smoothstep(0.06, 0.19, track)) * straight * endk * endk;
    float rut_k = lerp(0.7, 1.3, smoothstep(0.25, 0.75, Gn.fbm(p * 1.44 + 9.0)));
    float3 soil = Gn.lum(Dirt.rgb) * float3(1.42, 1.0, 0.58) * DirtScale;
    float body = clamp(0.68 + 0.5 * (Gn.fbm(p * float2(2.4, 2.4) + 5.0) - 0.5), 0.45, 0.9);
    body = max(body, 0.95 * (1.0 - smoothstep(0.25, 0.45, track)) * straight * endk);
    body *= lerp(0.4, 1.0, straight);
    float cgrass = (1.0 - smoothstep(0.2, 0.3, dd + 0.1 * (Gn.vn(p * 5.6) - 0.5))) * smoothstep(0.2, 0.45, Gn.vn(p * 2.4 + 9.0)) * 0.85 * straight;
    float3 dirt = lerp(alb, soil, body);
    dirt = lerp(dirt, alb * float3(1.05, 1.0, 0.85), cgrass);
    dirt *= lerp(1.0, 0.78, wetk);
    dirt *= 1.0 - lerp(0.22, 0.5, wetk) * rut * rut_k;
    dirt = lerp(dirt, dirt * float3(1.0, 0.9, 0.78) * 0.85, rut * wetk);
    float dirt_rough = lerp(0.9, 0.85, wetk);
    // Rut puddles: separate pools 0.3-1.4 m long in the ruts, in groups. 0.75/m noise gave
    // 3-5 m hard strips ("planks"); the 1.8/m noise breaks them, the ragged 0.1 m feather keeps
    // the outline irregular.
    float grp = smoothstep(0.45, 0.62, Gn.vn(m * 0.22 + 11.0));
    float blob = Gn.vn(m * 1.8 + 3.0) + 0.35 * (Gn.vn(m * 5.0 + 17.0) - 0.5);
    float dash = smoothstep(0.58, 0.72, blob) * grp;
    float redge = track + 0.07 * (Gn.vn(m * 7.0) - 0.5);
    float dpud = (1.0 - smoothstep(0.12, 0.27, redge)) * dash * straight * endk;
    float drim = (1.0 - smoothstep(0.2, 0.45, redge)) * smoothstep(0.5, 0.66, blob) * grp * straight * endk;
    dirt *= lerp(1.0, 0.65, drim * wetk);
    // A few wider pools across the track in low spots, broken up and kept off the edge.
    float low = smoothstep(0.72, 0.8, Gn.fbm(p * 0.96 + 21.0) + 0.12 * (Gn.vn(m * 1.4 + 5.0) - 0.5))
              * (1.0 - smoothstep(-0.9, -0.3, ed)) * smoothstep(0.35, 0.6, Gn.vn(m * 0.9 + 41.0));
    dpud = max(dpud, low) * wetk * RoadPuddle;

    // Junction mouth (JunctionMud): a tongue of mud carried off the track onto the asphalt,
    // reaching ~2.5 m in on the track's axis and less to the sides, broken into clods towards its
    // tip; the tyre tracks carry on through it and fade on the clean asphalt ~2 m further.
    float reach = (2.0 + 0.8 * (Gn.vn(p * 2.3 + 5.0) - 0.5)) * saturate(1.0 - dd * dd / 3.6);
    float into = -ea;                                   // metres onto the asphalt
    float tongue = (1.0 - smoothstep(reach - 0.6, reach + 0.1, into)) * smoothstep(0.25, 0.8, jn) * endk;
    float clods = smoothstep(0.35, 0.6, Gn.vn(m * 2.2 + 13.0) + 0.45 * (1.0 - smoothstep(0.0, reach, into)) + 0.12 * (Gn.vn(m * 9.0) - 0.5));
    float smear = tongue * clods * JunctionMud;
    float tyre = (1.0 - smoothstep(0.05, 0.2, track)) * (1.0 - smoothstep(0.0, reach + 2.0, into))
               * smoothstep(0.25, 0.8, jn) * endk * JunctionMud * step(-0.3, into);
    float3 mud = soil * float3(1.08, 1.0, 0.9) * lerp(1.0, 0.78, wetk);   // wet brown, lighter than wet asphalt
    asph = lerp(asph, mud, smear * 0.85);
    asph = lerp(asph, lerp(asph, mud * 0.7, 0.55), tyre * (1.0 - smear));
    asph *= 1.0 - 0.3 * tyre * smear;
    asph_rough = lerp(asph_rough, 0.65, max(smear, 0.6 * tyre));
    apud *= 1.0 - max(smear, tyre);
    // Cracks stay in the albedo only: through the specular the noise's iso-line drew dark loops.
    asph_spec *= 1.0 - 0.6 * max(smear, tyre);
    road_spec = lerp(asph_spec, 0.5, dirt_k);
    road_alb = lerp(asph, dirt, dirt_k);
    road_rough = lerp(asph_rough, dirt_rough, dirt_k);
    road_water = lerp(apud, dpud, dirt_k);

    // Verge 0.6-1.4 m beyond the road: trodden, greyed grass. Shoulder gravel on top.
    float vw = lerp(0.6, 1.4, Gn.vn(p * 1.6 + 17.0));
    float de = lerp(ea, ed, dirt_k);
    float verge = (1.0 - smoothstep(0.0, vw, de)) * step(0.0, de) * (1.0 - Bank);
    float3 vg = lerp(alb, Gn.lum(alb).xxx, 0.15 * wetk) * 0.92;
    alb = lerp(alb, vg, verge * 0.6 * (0.45 + 0.55 * Gn.vn(p * 9.0)));
    alb = lerp(alb, gravel, shoulder * (1.0 - Bank) * (1.0 - rcov));
}
alb = lerp(alb, road_alb, rcov);
rough = lerp(rough, road_rough, rcov);
water = max(water * (1.0 - rcov), road_water * rcov) * (1.0 - Bank);

// Water: albedo x0.55 under it, plus Godot's sky term: refl = sky * min(fresnel * mirror, cap),
// F = 0.1 + 0.9 (1 - n.v)^3; mirror 5 / cap 0.5 on asphalt, 2.5 / 0.2 on dirt, and a lower cap
// in the furrows (no pale blotches on the fields). It is put into the albedo: under a uniform
// overcast sky a mirror returns F x sky radiance, a diffuse surface albedo x sky radiance.
// UE's own reflection of a 0.06-rough puddle at the game camera's 45 deg is ~3 %: puddles read
// as dark holes, not water.
float fres = 0.1 + 0.9 * pow(1.0 - saturate(CamZ), 3.0);
// Asphalt puddles keep a small sky term: at 0.5 they came out paler than the asphalt, opaque
// chalk splats with hard edges; Godot's read as darker wet mottling with a faint sheen.
float r_road = lerp(min(fres * 1.5, 0.2), min(fres * 1.5, 0.16), dirt_k);
float r_all = lerp(min(fres * 2.5, FieldPudSky), r_road, rcov);
float ws = saturate(water);
alb = lerp(alb, alb * 0.55 * (1.0 - r_all) + PuddleSky * r_all, ws);
rough = lerp(rough, PuddleRough, ws);
if (Sel < 0.5) return float4(alb, rough);
// Puddles reflect through the albedo sky term only (Godot: SPECULAR x (1 - puddle)): UE's own
// reflection of a smooth puddle at the game camera returned the bright zenith, pale "chalk"
// ovals at 94-149 on asphalt at ~75.
if (Sel > 1.5) return float4(lerp(lerp(0.5, road_spec, rcov), PuddleSpecular, ws), 0, 0, 0);
return float4(saturate(water), rcov, pcov, 1.0 - dirt_k);
"""
