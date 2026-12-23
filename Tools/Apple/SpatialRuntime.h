
// A session owns one Gravity VM. Call only on the main thread. Copy the
// borrowed frame before calling into Gravity again.
typedef struct SpatialRuntime SpatialRuntime;
SpatialRuntime *spatial_create(const char *source, const char *entryPoint);
int spatial_restore(SpatialRuntime *game, const char *function, const char *state);
const char *spatial_error(SpatialRuntime *game);
typedef const void *SpatialRuntimeValue;
SpatialRuntimeValue spatial_frame(SpatialRuntime *game, double dt, int action, double x, double z, double lift);
void spatial_free(SpatialRuntime *game);

int spatial_count(SpatialRuntimeValue v);
SpatialRuntimeValue spatial_at(SpatialRuntimeValue v, int index);
const char *spatial_string(SpatialRuntimeValue v);
double spatial_number(SpatialRuntimeValue v);
