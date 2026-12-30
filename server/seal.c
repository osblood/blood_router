/* Encryption by the OpenSSL of the system: see seal.blood. Every function answers 0 when it worked. */
#include <openssl/evp.h>
#include <limits.h>
#include <stddef.h>
#include <stdint.h>

#define TAG 16

/* ChaCha20-Poly1305 of RFC 8439. `out` is the text and then the tag. */
int32_t hero_seal_close(const uint8_t *key, size_t key_len, const uint8_t *nonce, size_t nonce_len, const uint8_t *about, size_t about_len,
                        const uint8_t *text, size_t text_len, uint8_t *out, size_t out_len) {
    if (key_len != 32 || nonce_len != 12 || text_len > INT_MAX - TAG || about_len > INT_MAX || out_len != text_len + TAG) return 1;
    int n = 0, ok;
    EVP_CIPHER_CTX *c = EVP_CIPHER_CTX_new();
    ok = c && EVP_EncryptInit_ex(c, EVP_chacha20_poly1305(), NULL, key, nonce) == 1
        && (about_len == 0 || EVP_EncryptUpdate(c, NULL, &n, about, (int)about_len) == 1)
        && (text_len == 0 || EVP_EncryptUpdate(c, out, &n, text, (int)text_len) == 1)
        && EVP_EncryptFinal_ex(c, out + text_len, &n) == 1
        && EVP_CIPHER_CTX_ctrl(c, EVP_CTRL_AEAD_GET_TAG, TAG, out + text_len) == 1;
    EVP_CIPHER_CTX_free(c);
    return ok ? 0 : 1;
}

/* Leaves nothing in `out` when the tag is not right. */
int32_t hero_seal_open(const uint8_t *key, size_t key_len, const uint8_t *nonce, size_t nonce_len, const uint8_t *about, size_t about_len,
                       const uint8_t *sealed, size_t sealed_len, uint8_t *out, size_t out_len) {
    if (key_len != 32 || nonce_len != 12 || sealed_len < TAG || sealed_len > INT_MAX || about_len > INT_MAX || out_len != sealed_len - TAG) return 1;
    int n = 0, ok;
    EVP_CIPHER_CTX *c = EVP_CIPHER_CTX_new();
    ok = c && EVP_DecryptInit_ex(c, EVP_chacha20_poly1305(), NULL, key, nonce) == 1
        && (about_len == 0 || EVP_DecryptUpdate(c, NULL, &n, about, (int)about_len) == 1)
        && (out_len == 0 || EVP_DecryptUpdate(c, out, &n, sealed, (int)out_len) == 1)
        && EVP_CIPHER_CTX_ctrl(c, EVP_CTRL_AEAD_SET_TAG, TAG, (void *)(sealed + out_len)) == 1
        && EVP_DecryptFinal_ex(c, out + out_len, &n) == 1;
    EVP_CIPHER_CTX_free(c);
    if (!ok) OPENSSL_cleanse(out, out_len);
    return ok ? 0 : 1;
}

/* PBKDF2 with HMAC-SHA-512. */
int32_t hero_seal_derive(const uint8_t *words, size_t words_len, const uint8_t *salt, size_t salt_len, uint32_t rounds, uint8_t *out, size_t out_len) {
    if (words_len > INT_MAX || salt_len > INT_MAX || rounds == 0 || rounds > INT_MAX || out_len > INT_MAX) return 1;
    return PKCS5_PBKDF2_HMAC((const char *)words, (int)words_len, salt, (int)salt_len, (int)rounds, EVP_sha512(), (int)out_len, out) == 1 ? 0 : 1;
}

void hero_seal_wipe(uint8_t *out, size_t out_len) { OPENSSL_cleanse(out, out_len); }
