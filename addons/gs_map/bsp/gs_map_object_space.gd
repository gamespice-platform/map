class_name GSMapObjectSpace
extends RefCounted
## Lets meshes whose material works in object space (a triplanar [BaseMaterial3D] without the world option) be baked into a merged chunk without their texture shifting.
## A triplanar texture reads the vertex's position and normal in the mesh's own space; a chunk has a different origin, so the same material would sample elsewhere. [method replacement] gives a [ShaderMaterial] drawing the same look from per-vertex custom data instead ([constant POSITION] holds the mesh-space position, [constant NORMAL] the mesh-space normal), and [method bake] adds that data to a surface's arrays before the merge moves the vertices.
## Only plain materials convert: an albedo colour and texture, a vertex colour, roughness, metallic and specular, one cull mode. Anything else (normal maps, emission, transparency, a second UV set, a next pass) returns null and the mesh keeps its node.

## The custom channel carrying a vertex's position in its mesh's space, and the one carrying its normal.
const POSITION := Mesh.ARRAY_CUSTOM0
const NORMAL := Mesh.ARRAY_CUSTOM1
## The surface format bits for the two custom channels (three floats each).
const FORMAT := (Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)

const _FILTERS: Array[String] = ["filter_nearest", "filter_linear", "filter_nearest_mipmap", "filter_linear_mipmap",
		"filter_nearest_mipmap_anisotropic", "filter_linear_mipmap_anisotropic"]
const _CULLS: Array[String] = ["cull_back", "cull_front", "cull_disabled"]

static var _shaders := {}      # variant key -> Shader
static var _made := {}         # source material instance id -> ShaderMaterial or null


## The [ShaderMaterial] drawing [param m] from custom vertex data, or null when [param m] is not a plain triplanar material (cached per material).
static func replacement(m: Material) -> ShaderMaterial:
	var id := m.get_instance_id()
	if _made.has(id):
		return _made[id]
	var made := _make(m)
	_made[id] = made
	return made


static func _make(m: Material) -> ShaderMaterial:
	if not m is BaseMaterial3D:
		return null
	var b := m as BaseMaterial3D
	if not _plain(b):
		return null
	var tex := b.albedo_texture
	var vcol := b.vertex_color_use_as_albedo
	var repeat := b.texture_repeat
	var key := "%d|%d|%s|%s|%d" % [b.cull_mode, b.texture_filter, tex != null, vcol, 1 if repeat else 0]
	if not _shaders.has(key):
		var sh := Shader.new()
		sh.code = _code(b.cull_mode, b.texture_filter, tex != null, vcol, repeat)
		_shaders[key] = sh
	var sm := ShaderMaterial.new()
	sm.shader = _shaders[key]
	sm.set_shader_parameter(&"albedo", b.albedo_color)
	sm.set_shader_parameter(&"roughness", b.roughness)
	sm.set_shader_parameter(&"metallic", b.metallic)
	sm.set_shader_parameter(&"specular", b.metallic_specular)
	sm.set_shader_parameter(&"uv1_scale", b.uv1_scale)
	sm.set_shader_parameter(&"uv1_offset", b.uv1_offset)
	sm.set_shader_parameter(&"uv1_blend_sharpness", b.uv1_triplanar_sharpness)
	if tex != null:
		sm.set_shader_parameter(&"texture_albedo", tex)
	sm.render_priority = b.render_priority
	return sm


## Whether [param b] is a plain opaque triplanar material of object space that [method _code] reproduces.
static func _plain(b: BaseMaterial3D) -> bool:
	if not b.uv1_triplanar or b.uv1_world_triplanar or b.uv2_triplanar or b.next_pass != null:
		return false
	if b.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL or b.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
			or b.blend_mode != BaseMaterial3D.BLEND_MODE_MIX or b.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED \
			or b.diffuse_mode != BaseMaterial3D.DIFFUSE_BURLEY or b.specular_mode != BaseMaterial3D.SPECULAR_SCHLICK_GGX \
			or b.depth_draw_mode != BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY or b.grow or b.distance_fade_mode != BaseMaterial3D.DISTANCE_FADE_DISABLED \
			or b.proximity_fade_enabled:
		return false
	for f in BaseMaterial3D.FEATURE_MAX:
		if b.get_feature(f as BaseMaterial3D.Feature):
			return false
	for t in BaseMaterial3D.TEXTURE_MAX:
		if t != BaseMaterial3D.TEXTURE_ALBEDO and b.get_texture(t as BaseMaterial3D.TextureParam) != null:
			return false
	for fl in BaseMaterial3D.FLAG_MAX:
		var on := b.get_flag(fl as BaseMaterial3D.Flags)
		match fl:
			BaseMaterial3D.FLAG_ALBEDO_FROM_VERTEX_COLOR, BaseMaterial3D.FLAG_UV1_USE_TRIPLANAR, BaseMaterial3D.FLAG_USE_TEXTURE_REPEAT:
				pass
			_:
				if on:
					return false
	return true


## [param arrays] (one surface's arrays, vertices and normals in the mesh's space) with the custom channels the replacement reads added, or an empty array when it has no normals.
static func bake(arrays: Array) -> Array:
	var normals: Variant = arrays[Mesh.ARRAY_NORMAL]
	if normals == null:
		return []
	var out := arrays.duplicate()
	out[POSITION] = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).to_byte_array().to_float32_array()
	out[NORMAL] = (normals as PackedVector3Array).to_byte_array().to_float32_array()
	return out


## The shader reading the custom channels, with the generated one's triplanar blend, sampling and shading inputs.
static func _code(cull: int, filter: int, textured: bool, vcol: bool, repeat: bool) -> String:
	var s := "shader_type spatial;\nrender_mode %s, diffuse_burley, specular_schlick_ggx;\n" % _CULLS[clampi(cull, 0, 2)]
	s += "uniform vec4 albedo : source_color;\nuniform float roughness : hint_range(0,1);\nuniform float metallic;\nuniform float specular : hint_range(0,1);\n"
	if textured:
		s += "uniform sampler2D texture_albedo : source_color, %s, %s;\n" % [_FILTERS[clampi(filter, 0, 5)], "repeat_enable" if repeat else "repeat_disable"]
	s += "uniform vec3 uv1_scale;\nuniform vec3 uv1_offset;\nuniform float uv1_blend_sharpness;\n"
	s += "varying vec3 uv1_triplanar_pos;\nvarying vec3 uv1_power_normal;\n"
	if vcol:
		s += "varying vec4 vcolor;\n"
	s += "void vertex() {\n"
	s += "\tuv1_power_normal = pow(abs(CUSTOM1.xyz), vec3(uv1_blend_sharpness));\n\tuv1_power_normal /= dot(uv1_power_normal, vec3(1.0));\n"
	s += "\tuv1_triplanar_pos = CUSTOM0.xyz * uv1_scale + uv1_offset;\n\tuv1_triplanar_pos *= vec3(1.0, -1.0, 1.0);\n"
	if vcol:
		s += "\tvcolor = COLOR;\n"
	s += "}\n"
	if textured:
		s += "vec4 triplanar_texture(sampler2D p_sampler, vec3 p_weights, vec3 p_triplanar_pos) {\n\tvec4 samp = vec4(0.0);\n"
		s += "\tsamp += texture(p_sampler, p_triplanar_pos.xy) * p_weights.z;\n\tsamp += texture(p_sampler, p_triplanar_pos.xz) * p_weights.y;\n"
		s += "\tsamp += texture(p_sampler, p_triplanar_pos.zy * vec2(-1.0, 1.0)) * p_weights.x;\n\treturn samp;\n}\n"
	s += "void fragment() {\n"
	if textured:
		s += "\tvec4 albedo_tex = triplanar_texture(texture_albedo, uv1_power_normal, uv1_triplanar_pos);\n"
	else:
		s += "\tvec4 albedo_tex = vec4(1.0);\n"
	if vcol:
		s += "\talbedo_tex *= vcolor;\n"
	s += "\tALBEDO = albedo.rgb * albedo_tex.rgb;\n\tMETALLIC = metallic;\n\tROUGHNESS = roughness;\n\tSPECULAR = specular;\n}\n"
	return s
