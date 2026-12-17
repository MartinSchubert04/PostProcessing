// Color del aire en el horizonte. Lo comparten el cielo y la niebla de las superficies,
// así lo lejano se funde con lo que tiene detrás.

// Rumbo del atardecer en radianes (0 = -Z, positivo hacia +X).
// KeyLight en scenes/looks/arcane.tscn apunta desde ahí: si cambia uno, cambiar el otro.
const float SUNSET_AZIMUTH = 0.9;
const vec3 HORIZON_COLOR = vec3(0.055, 0.150, 0.175); // lineal
const vec3 SUNSET_COLOR = vec3(0.800, 0.235, 0.085);  // lineal

float sunset_amount(float azimuth) {
	return pow(cos(azimuth - SUNSET_AZIMUTH) * 0.5 + 0.5, 4.0);
}

vec3 air_color(float azimuth) {
	return mix(HORIZON_COLOR, SUNSET_COLOR, sunset_amount(azimuth) * 0.75);
}
