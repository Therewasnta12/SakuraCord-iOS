#ifndef GATEWAY_RECEIVER_H
#define GATEWAY_RECEIVER_H

#include <stddef.h>
#include <stdint.h>

/// Parses one Gateway JSON payload into a flat tagged buffer (see lib.rs for the layout).
/// Returns 0 on success; `*out` must then be released with `gw_free`.
int32_t gw_parse(const uint8_t *data, size_t len, uint8_t **out, size_t *out_len);
void gw_free(uint8_t *ptr, size_t len);

typedef struct GwDecoder GwDecoder;

/// `kind`: 0 = zlib-stream, 1 = zstd-stream. Returns NULL if the decompressor cannot be created.
GwDecoder *gw_decoder_new(int32_t kind, size_t max_compressed, size_t max_decompressed);
void gw_decoder_free(GwDecoder *decoder);

/// Feeds one WebSocket message and returns the complete payloads it finished, as a u32 count followed by
/// u32-length-prefixed payloads. Returns 0 on success (release `*out` with `gw_free`); otherwise
/// 1 = compressed buffer limit, 2 = decompressed payload limit (both set `*observed`), 3 = decompression failed.
int32_t gw_decoder_append(GwDecoder *decoder, const uint8_t *data, size_t len, uint8_t **out, size_t *out_len, size_t *observed);

#endif
