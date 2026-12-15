#if defined(__wasi__)
#include <alloca.h>
#endif

/* Enable miniaudio's built-in Vorbis adapter and compile its decoder once. */
#define STB_VORBIS_HEADER_ONLY
#include "ThirdParty/stb_vorbis.c"
#undef STB_VORBIS_HEADER_ONLY

#define MINIAUDIO_IMPLEMENTATION
#include "include/miniaudio.h"

#include "ThirdParty/stb_vorbis.c"
