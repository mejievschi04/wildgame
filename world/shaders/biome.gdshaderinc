// Climate and ground cover read from the world concept (ForestWorld.*_at): two maps over the baked square
// (x, z -4200..4200), written by tools/bake_reference_world.py bake_biomes:
//   biome_a  R snowy taiga (alpine plateau)  G jungle  B steppe  A red rock (badlands, canyon)
//   biome_b  R tundra (the cold fringe round the plateau)  G sand (Arun basin)  B swamp  A painted forest
global uniform sampler2D biome_a : filter_linear, repeat_disable;
global uniform sampler2D biome_b : filter_linear, repeat_disable;

vec2 biome_uv(vec2 p) {
	return (p + 4200.0) / 8400.0;
}

float jungle_at(vec2 p) { return textureLod(biome_a, biome_uv(p), 0.0).g; }
float taiga_at(vec2 p) { return textureLod(biome_a, biome_uv(p), 0.0).r; }
float steppe_at(vec2 p) { return textureLod(biome_a, biome_uv(p), 0.0).b; }
float redrock_at(vec2 p) { return textureLod(biome_a, biome_uv(p), 0.0).a; }
float tundra_at(vec2 p) { return textureLod(biome_b, biome_uv(p), 0.0).r; }
float sand_at(vec2 p) { return textureLod(biome_b, biome_uv(p), 0.0).g; }
float swamp_at(vec2 p) { return textureLod(biome_b, biome_uv(p), 0.0).b; }
float painted_forest_at(vec2 p) { return textureLod(biome_b, biome_uv(p), 0.0).a; }

// No glacier on the C3 world (kept for the shaders that read it).
float glacier_at(vec2 p) { return 0.0; }
