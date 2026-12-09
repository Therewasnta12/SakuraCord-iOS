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

/// Feeds one WebSocket message and returns the payload it finished, if any, as a u32 count (0 or 1) followed by
/// a u32 length and the payload. Returns 0 on success (release `*out` with `gw_free`); otherwise
/// 1 = compressed buffer limit, 2 = decompressed payload limit (both set `*observed`), 3 = decompression failed.
int32_t gw_decoder_append(GwDecoder *decoder, const uint8_t *data, size_t len, uint8_t **out, size_t *out_len, size_t *observed);

typedef struct GwSocket GwSocket;

/// Connects a `wss://` WebSocket. Returns 0 and sets `*out`, or 1 on failure.
int32_t gw_ws_connect(const char *url, size_t max_message, GwSocket **out);
/// Blocks for the next data message: 0 with `*kind` 0 (text) / 1 (binary), 1 once closed, 2 on failure.
/// Release `*out` with `gw_free`.
int32_t gw_ws_receive(GwSocket *socket, int32_t *kind, uint8_t **out, size_t *out_len);
int32_t gw_ws_send(GwSocket *socket, const uint8_t *data, size_t len);
void gw_ws_close(GwSocket *socket, int32_t code);
int32_t gw_ws_close_code(GwSocket *socket);
void gw_ws_free(GwSocket *socket);

/// One HTTPS request. `headers` is `Name: value` lines. On success `*out` holds a u16 status, a u32 header
/// length, the header lines, then the body (release with `gw_free`). 1 = invalid, 2 = timed out, 3 = connection failed.
int32_t gw_http_request(const char *method, const char *url, const char *headers, const uint8_t *body, size_t body_len,
                        uint32_t timeout_ms, uint8_t **out, size_t *out_len);

#endif
