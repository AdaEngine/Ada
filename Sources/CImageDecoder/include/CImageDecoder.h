#ifndef ADA_IMAGE_DECODER_H
#define ADA_IMAGE_DECODER_H

#ifdef __cplusplus
extern "C" {
#endif

int ada_image_can_decode(const unsigned char *data, int length);
int ada_image_info(const unsigned char *data, int length, int *width, int *height);
unsigned char *ada_image_decode(const unsigned char *data, int length, int *width, int *height);
void ada_image_free(unsigned char *pixels);
/// Inflates a raw DEFLATE stream into a caller buffer. Returns the decoded byte count or -1.
int ada_inflate_raw(const unsigned char *input, int length, unsigned char *output, int capacity);

#ifdef __cplusplus
}
#endif

#endif
