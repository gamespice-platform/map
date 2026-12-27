shader_type spatial;
render_mode ambient_light_disabled;

// The map author's baked light (UV2 into an RGB9E5 atlas page) times a world-triplanar albedo.
// The lightmap is emission; the scene's sun adds its shadowed diffuse on top, because the author's bake of an outdoor sun is often near black.
// Ambient is the floor of the bake (the sky term), not Godot's ambient, which would count the bounce twice.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lightmap : filter_linear, repeat_disable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float metres = 2.0;
// Where a lit surface's output starts its shoulder: above it the colour eases toward 1 and never clips, so a pale
// (cream, white) wall under a bright bake keeps its texture instead of reading as a flat white sheet. 0 turns it off.
uniform float highlight_knee = 0.8;
uniform bool use_uv = false;    // the author's own texture: sampled at the mesh UV (source coordinate over source size), not triplanar
uniform float sharpness = 4.0;
uniform float exposure = 1.0;
uniform float emissive = 0.0;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ao_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D albedo2_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_blend = false;
uniform bool has_normal = false;
uniform bool has_roughness = false;
uniform bool has_ao = false;
uniform vec3 floor_light : source_color = vec3(0.0);
// How much of floor_light the darkest texel gets. 1 is a hard floor (max(baked, floor)): every shadow under it reads as one
// flat level, which flattened 60-100% of most converted maps. Below 1 the lift fades out as the bake rises, so the author's
// shadows keep their order and a bright bake is untouched; GSMapBspMesh.floor_lift sets it.
uniform float floor_lift = 1.0;
uniform float max_chroma_ratio = 0.0;
uniform bool terrain = false;    // a ground-sized surface: triplanar weights from the faceted normal (displacement normals are smoothed, so a steep step would sample the top projection and smear), and a slow second sample breaks the tiling bands
uniform float flat_shade = 0.0;    // a bake with no sun direction (horizontal sun, flat ambient) reads fullbright: darken down-facing and side faces by this much


vec3 floored(vec3 baked) {
	if (floor_lift >= 1.0) {
		return max(baked, floor_light);
	}
	return baked + floor_light * max(floor_lift, 0.0) * exp(-baked / max(floor_light, vec3(0.001)));
}

varying vec3 wpos;
varying vec3 wnorm;
varying float blend_w;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize(mat3(MODEL_MATRIX) * NORMAL);
	blend_w = COLOR.r;
}

// Pulls a bake toward its own mean until brightest/dimmest channel is within max_chroma_ratio (0 = off); GSMapSurfaces.limit_chroma is the CPU twin.
vec3 limit_chroma(vec3 c) {
	float g = (c.r + c.g + c.b) / 3.0;
	float hi = max(c.r, max(c.g, c.b));
	float lo = min(c.r, min(c.g, c.b));
	float denom = hi + (max_chroma_ratio - 1.0) * g - max_chroma_ratio * lo;
	if (g > 0.0 && denom > 0.0) {
		c = vec3(g) + (c - vec3(g)) * min(1.0, (max_chroma_ratio - 1.0) * g / denom);
	}
	return c;
}

// A tangent normal from red and green alone: an imported normal map is two-channel (RGTC), and so is a raw one once slimmed.
vec3 unpack_normal(vec2 rg) {
	vec2 xy = rg * 2.0 - 1.0;
	return vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
}

// Triplanar normal map by whiteout blending, in world space.
vec3 world_normal(vec3 wn, vec3 w) {
	vec3 tx = unpack_normal(texture(normal_tex, wpos.zy / metres).xy);
	vec3 ty = unpack_normal(texture(normal_tex, wpos.xz / metres).xy);
	vec3 tz = unpack_normal(texture(normal_tex, wpos.xy / metres).xy);
	vec3 sg = sign(wn);
	tx = vec3(tx.xy * sg.x + wn.zy, abs(tx.z) * wn.x);
	ty = vec3(ty.xy * sg.y + wn.xz, abs(ty.z) * wn.y);
	tz = vec3(tz.xy * sg.z + wn.xy, abs(tz.z) * wn.z);
	return normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
}

// The weather, time of day and level brightness over the baked light (GSSimSkyLight); the defaults change nothing.
uniform float gs_sky_flat = 0.0;
uniform vec3 gs_sky_mul = vec3(1.0);
uniform float gs_sky_lamps = 0.0;

// Flattens the baked sun shadows toward one shade, then tints and dims; a lamp's texels stay lit.
vec3 gs_sky_light(vec3 light, vec3 baked) {
	float y = max(dot(light, vec3(0.299, 0.587, 0.114)), 0.001);
	float lamp = gs_sky_lamps * smoothstep(0.85, 0.98, dot(baked, vec3(0.299, 0.587, 0.114)));
	return light * ((y + (0.5 - y) * gs_sky_flat) / y) * mix(gs_sky_mul, vec3(1.0), lamp);
}

void fragment() {
	vec3 gn = wnorm;
	if (terrain) {
		gn = normalize(cross(dFdx(wpos), dFdy(wpos)));
	}
	vec3 w = pow(abs(gn), vec3(sharpness));
	w /= w.x + w.y + w.z;
	vec3 s = (texture(albedo_tex, wpos.zy / metres).rgb * w.x
			+ texture(albedo_tex, wpos.xz / metres).rgb * w.y
			+ texture(albedo_tex, wpos.xy / metres).rgb * w.z) * tint;
	if (terrain) {
		vec3 s2 = (texture(albedo_tex, wpos.zy / (metres * 4.7)).rgb * w.x
				+ texture(albedo_tex, wpos.xz / (metres * 4.7)).rgb * w.y
				+ texture(albedo_tex, wpos.xy / (metres * 4.7)).rgb * w.z) * tint;
		s = mix(s, s2 * (dot(s, vec3(0.3333)) / max(dot(s2, vec3(0.3333)), 0.02)), 0.5);
	}
	if (use_uv) {
		s = texture(albedo_tex, UV).rgb * tint;
	}
	if (has_blend && use_uv) {
		s = mix(s, texture(albedo2_tex, UV).rgb * tint, blend_w);    // the author's own blend: linear in the vertex alpha
	} else if (has_blend) {
		vec3 s2 = (texture(albedo2_tex, wpos.zy / metres).rgb * w.x
				+ texture(albedo2_tex, wpos.xz / metres).rgb * w.y
				+ texture(albedo2_tex, wpos.xy / metres).rgb * w.z) * tint;
		if (terrain) {
			vec3 s3 = (texture(albedo2_tex, wpos.zy / (metres * 4.7)).rgb * w.x
					+ texture(albedo2_tex, wpos.xz / (metres * 4.7)).rgb * w.y
					+ texture(albedo2_tex, wpos.xy / (metres * 4.7)).rgb * w.z) * tint;
			s2 = mix(s2, s3 * (dot(s2, vec3(0.3333)) / max(dot(s3, vec3(0.3333)), 0.02)), 0.5);
		}
		s = mix(s, s2, smoothstep(0.25, 0.75, blend_w));
	}
	vec3 baked = texture(lightmap, UV2).rgb * exposure;
	if (max_chroma_ratio > 0.0) {
		baked = limit_chroma(baked);
	}
	vec3 light = emissive > 0.0 ? vec3(emissive) : floored(baked);
	// A low sun bakes far above 1 (red 3.7 on the Atix street) and the filmic curve clips that to flat yellow: the overshoot
	// rolls off toward 1.5 and bleaches toward grey, as film does. At or below 1 nothing changes, so ordinary bakes are untouched.
	float peak = max(light.r, max(light.g, light.b));
	if (peak > 1.0) {
		float bleach = clamp((peak - 1.0) / 3.0, 0.0, 0.6);
		light *= (1.0 + 0.5 * (1.0 - exp(-(peak - 1.0) / 0.5))) / peak;
		light = mix(light, vec3(dot(light, vec3(0.3333))), bleach);
	}
	if (emissive <= 0.0) {
		light = gs_sky_light(light, baked);
	}
	if (flat_shade > 0.0) {
		light *= 1.0 - flat_shade * (1.0 - clamp(0.5 + 0.5 * dot(wnorm, normalize(vec3(0.4, 0.8, 0.3))), 0.0, 1.0));
	}
	float ao = 1.0;
	if (has_ao) {
		ao = (texture(ao_tex, wpos.zy / metres).r * w.x + texture(ao_tex, wpos.xz / metres).r * w.y + texture(ao_tex, wpos.xy / metres).r * w.z);
	}
	float rough = 1.0;
	if (has_roughness) {
		rough = (texture(rough_tex, wpos.zy / metres).r * w.x + texture(rough_tex, wpos.xz / metres).r * w.y + texture(rough_tex, wpos.xy / metres).r * w.z);
	}
	if (has_normal) {
		NORMAL = normalize((VIEW_MATRIX * vec4(world_normal(normalize(wnorm), w), 0.0)).xyz);
	}
	// Where the bake is already bright the sun would count twice: its diffuse fades out.
	ALBEDO = s * (1.0 - smoothstep(0.15, 0.6, dot(light, vec3(0.3333))));
	ROUGHNESS = rough;
	SPECULAR = has_roughness ? 0.5 : 0.0;
	vec3 e = s * light * ao;
	float top = max(e.r, max(e.g, e.b));
	if (highlight_knee > 0.0 && emissive <= 0.0 && top > highlight_knee) {
		float room = 1.0 - highlight_knee;
		e *= (highlight_knee + room * (1.0 - exp(-(top - highlight_knee) / room))) / top;
	}
	EMISSION = e;
}
