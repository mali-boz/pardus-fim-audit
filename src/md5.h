#ifndef PARDUS_FIM_MD5_H
#define PARDUS_FIM_MD5_H

#include <stddef.h>
#include <stdint.h>

#define MD5_DIGEST_SIZE 16U
#define MD5_HEX_LEN     33U

typedef struct {
    uint32_t state[4];
    uint64_t bitcount;
    uint8_t  buffer[64];
} md5_ctx_t;

void md5_init(md5_ctx_t *ctx);
void md5_update(md5_ctx_t *ctx, const uint8_t *data, size_t len);
void md5_final(md5_ctx_t *ctx, uint8_t digest[MD5_DIGEST_SIZE]);
void md5_to_hex(const uint8_t digest[MD5_DIGEST_SIZE], char hex_out[MD5_HEX_LEN]);

/*
 * Verilen dosyanin MD5 ozetini hesaplar ve kucuk harfli 32 karakterlik
 * hexadecimal dize olarak hex_out icine yazar.
 * Basariliysa 0, hata durumunda -1 doner (errno korunur).
 */
int md5_file(const char *path, char hex_out[MD5_HEX_LEN]);

#endif /* PARDUS_FIM_MD5_H */
