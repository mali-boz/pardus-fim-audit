#include "md5.h"

#include <errno.h>
#include <stdio.h>
#include <string.h>

#define MD5_IO_BUF_SIZE 16384U

static const uint32_t MD5_K[64] = {
    0xd76aa478U, 0xe8c7b756U, 0x242070dbU, 0xc1bdceeeU,
    0xf57c0fafU, 0x4787c62aU, 0xa8304613U, 0xfd469501U,
    0x698098d8U, 0x8b44f7afU, 0xffff5bb1U, 0x895cd7beU,
    0x6b901122U, 0xfd987193U, 0xa679438eU, 0x49b40821U,
    0xf61e2562U, 0xc040b340U, 0x265e5a51U, 0xe9b6c7aaU,
    0xd62f105dU, 0x02441453U, 0xd8a1e681U, 0xe7d3fbc8U,
    0x21e1cde6U, 0xc33707d6U, 0xf4d50d87U, 0x455a14edU,
    0xa9e3e905U, 0xfcefa3f8U, 0x676f02d9U, 0x8d2a4c8aU,
    0xfffa3942U, 0x8771f681U, 0x6d9d6122U, 0xfde5380cU,
    0xa4beea44U, 0x4bdecfa9U, 0xf6bb4b60U, 0xbebfbc70U,
    0x289b7ec6U, 0xeaa127faU, 0xd4ef3085U, 0x04881d05U,
    0xd9d4d039U, 0xe6db99e5U, 0x1fa27cf8U, 0xc4ac5665U,
    0xf4292244U, 0x432aff97U, 0xab9423a7U, 0xfc93a039U,
    0x655b59c3U, 0x8f0ccc92U, 0xffeff47dU, 0x85845dd1U,
    0x6fa87e4fU, 0xfe2ce6e0U, 0xa3014314U, 0x4e0811a1U,
    0xf7537e82U, 0xbd3af235U, 0x2ad7d2bbU, 0xeb86d391U
};

static const uint32_t MD5_S[64] = {
    7U, 12U, 17U, 22U,  7U, 12U, 17U, 22U,  7U, 12U, 17U, 22U,  7U, 12U, 17U, 22U,
    5U,  9U, 14U, 20U,  5U,  9U, 14U, 20U,  5U,  9U, 14U, 20U,  5U,  9U, 14U, 20U,
    4U, 11U, 16U, 23U,  4U, 11U, 16U, 23U,  4U, 11U, 16U, 23U,  4U, 11U, 16U, 23U,
    6U, 10U, 15U, 21U,  6U, 10U, 15U, 21U,  6U, 10U, 15U, 21U,  6U, 10U, 15U, 21U
};

static inline uint32_t rotl32(uint32_t x, uint32_t n)
{
    return (x << n) | (x >> (32U - n));
}

static inline uint32_t load_le32(const uint8_t *p)
{
    return ((uint32_t)p[0])
         | ((uint32_t)p[1] << 8)
         | ((uint32_t)p[2] << 16)
         | ((uint32_t)p[3] << 24);
}

static inline void store_le32(uint8_t *p, uint32_t v)
{
    p[0] = (uint8_t)(v & 0xffU);
    p[1] = (uint8_t)((v >> 8) & 0xffU);
    p[2] = (uint8_t)((v >> 16) & 0xffU);
    p[3] = (uint8_t)((v >> 24) & 0xffU);
}

static void md5_transform(uint32_t state[4], const uint8_t block[64])
{
    uint32_t m[16];
    for (size_t i = 0; i < 16U; ++i) {
        m[i] = load_le32(block + (i * 4U));
    }

    uint32_t a = state[0];
    uint32_t b = state[1];
    uint32_t c = state[2];
    uint32_t d = state[3];

    for (size_t i = 0; i < 64U; ++i) {
        uint32_t f;
        size_t g;

        if (i < 16U) {
            f = (b & c) | ((~b) & d);
            g = i;
        } else if (i < 32U) {
            f = (d & b) | ((~d) & c);
            g = (5U * i + 1U) % 16U;
        } else if (i < 48U) {
            f = b ^ c ^ d;
            g = (3U * i + 5U) % 16U;
        } else {
            f = c ^ (b | (~d));
            g = (7U * i) % 16U;
        }

        uint32_t next_b = b + rotl32(a + f + MD5_K[i] + m[g], MD5_S[i]);
        a = d;
        d = c;
        c = b;
        b = next_b;
    }

    state[0] += a;
    state[1] += b;
    state[2] += c;
    state[3] += d;
}

void md5_init(md5_ctx_t *ctx)
{
    ctx->state[0] = 0x67452301U;
    ctx->state[1] = 0xefcdab89U;
    ctx->state[2] = 0x98badcfeU;
    ctx->state[3] = 0x10325476U;
    ctx->bitcount = 0U;
    memset(ctx->buffer, 0, sizeof(ctx->buffer));
}

void md5_update(md5_ctx_t *ctx, const uint8_t *data, size_t len)
{
    if (len == 0U) {
        return;
    }

    size_t idx = (size_t)((ctx->bitcount >> 3) & 63U);
    ctx->bitcount += (uint64_t)len << 3;

    size_t offset = 0U;
    if (idx > 0U) {
        size_t fill = 64U - idx;
        if (len < fill) {
            memcpy(ctx->buffer + idx, data, len);
            return;
        }
        memcpy(ctx->buffer + idx, data, fill);
        md5_transform(ctx->state, ctx->buffer);
        offset = fill;
    }

    while (offset + 64U <= len) {
        md5_transform(ctx->state, data + offset);
        offset += 64U;
    }

    if (offset < len) {
        memcpy(ctx->buffer, data + offset, len - offset);
    }
}

void md5_final(md5_ctx_t *ctx, uint8_t digest[MD5_DIGEST_SIZE])
{
    uint8_t bitlen[8];
    store_le32(bitlen, (uint32_t)(ctx->bitcount & 0xffffffffU));
    store_le32(bitlen + 4, (uint32_t)(ctx->bitcount >> 32));

    size_t idx = (size_t)((ctx->bitcount >> 3) & 63U);
    size_t pad_len = (idx < 56U) ? (56U - idx) : (120U - idx);

    uint8_t pad[64];
    memset(pad, 0, sizeof(pad));
    pad[0] = 0x80U;

    md5_update(ctx, pad, pad_len);
    md5_update(ctx, bitlen, sizeof(bitlen));

    for (size_t i = 0; i < 4U; ++i) {
        store_le32(digest + (i * 4U), ctx->state[i]);
    }

    memset(ctx, 0, sizeof(*ctx));
}

void md5_to_hex(const uint8_t digest[MD5_DIGEST_SIZE], char hex_out[MD5_HEX_LEN])
{
    static const char HEX_DIGITS[] = "0123456789abcdef";
    for (size_t i = 0; i < MD5_DIGEST_SIZE; ++i) {
        hex_out[i * 2U]      = HEX_DIGITS[(digest[i] >> 4) & 0x0fU];
        hex_out[i * 2U + 1U] = HEX_DIGITS[digest[i] & 0x0fU];
    }
    hex_out[MD5_HEX_LEN - 1U] = '\0';
}

int md5_file(const char *path, char hex_out[MD5_HEX_LEN])
{
    if (path == NULL || hex_out == NULL) {
        errno = EINVAL;
        return -1;
    }

    FILE *fp = fopen(path, "rb");
    if (fp == NULL) {
        return -1;
    }

    md5_ctx_t ctx;
    md5_init(&ctx);

    uint8_t buf[MD5_IO_BUF_SIZE];
    for (;;) {
        size_t n = fread(buf, 1U, sizeof(buf), fp);
        if (n > 0U) {
            md5_update(&ctx, buf, n);
        }
        if (n < sizeof(buf)) {
            if (ferror(fp)) {
                int saved_errno = errno;
                fclose(fp);
                errno = saved_errno;
                return -1;
            }
            break;
        }
    }

    if (fclose(fp) != 0) {
        return -1;
    }

    uint8_t digest[MD5_DIGEST_SIZE];
    md5_final(&ctx, digest);
    md5_to_hex(digest, hex_out);
    return 0;
}
