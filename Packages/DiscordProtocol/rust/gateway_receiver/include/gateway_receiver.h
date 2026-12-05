#ifndef GATEWAY_RECEIVER_H
#define GATEWAY_RECEIVER_H

#include <stddef.h>
#include <stdint.h>

/// Parses one Gateway JSON payload into a flat tagged buffer (see lib.rs for the layout).
/// Returns 0 on success; `*out` must then be released with `gw_free`.
int32_t gw_parse(const uint8_t *data, size_t len, uint8_t **out, size_t *out_len);
void gw_free(uint8_t *ptr, size_t len);

#endif
