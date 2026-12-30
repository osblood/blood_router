/* Keys and signatures by the OpenSSL of the system: see keys.blood. Every function answers 0 when it worked. */
#include <openssl/bn.h>
#include <openssl/core_names.h>
#include <openssl/ec.h>
#include <openssl/ecdsa.h>
#include <openssl/evp.h>
#include <openssl/param_build.h>
#include <limits.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#define TAG 16

static int raw_public(int kind, const uint8_t *seed, uint8_t *out) {
    size_t n = 32;
    EVP_PKEY *k = EVP_PKEY_new_raw_private_key(kind, NULL, seed, 32);
    int ok = k && EVP_PKEY_get_raw_public_key(k, out, &n) == 1 && n == 32;
    EVP_PKEY_free(k);
    return ok ? 0 : 1;
}

int32_t hero_keys_ed_public(const uint8_t *seed, size_t seed_len, uint8_t *out, size_t out_len) {
    return seed_len == 32 && out_len == 32 ? raw_public(EVP_PKEY_ED25519, seed, out) : 1;
}

int32_t hero_keys_x_public(const uint8_t *seed, size_t seed_len, uint8_t *out, size_t out_len) {
    return seed_len == 32 && out_len == 32 ? raw_public(EVP_PKEY_X25519, seed, out) : 1;
}

int32_t hero_keys_ed_sign(const uint8_t *seed, size_t seed_len, const uint8_t *text, size_t text_len, uint8_t *out, size_t out_len) {
    if (seed_len != 32 || out_len != 64) return 1;
    size_t n = 64;
    EVP_PKEY *k = EVP_PKEY_new_raw_private_key(EVP_PKEY_ED25519, NULL, seed, 32);
    EVP_MD_CTX *c = EVP_MD_CTX_new();
    int ok = k && c && EVP_DigestSignInit(c, NULL, NULL, NULL, k) == 1 && EVP_DigestSign(c, out, &n, text, text_len) == 1 && n == 64;
    EVP_MD_CTX_free(c);
    EVP_PKEY_free(k);
    return ok ? 0 : 1;
}

int32_t hero_keys_ed_check(const uint8_t *pub, size_t pub_len, const uint8_t *text, size_t text_len, const uint8_t *sig, size_t sig_len) {
    if (pub_len != 32 || sig_len != 64) return 1;
    EVP_PKEY *k = EVP_PKEY_new_raw_public_key(EVP_PKEY_ED25519, NULL, pub, 32);
    EVP_MD_CTX *c = EVP_MD_CTX_new();
    int ok = k && c && EVP_DigestVerifyInit(c, NULL, NULL, NULL, k) == 1 && EVP_DigestVerify(c, sig, 64, text, text_len) == 1;
    EVP_MD_CTX_free(c);
    EVP_PKEY_free(k);
    return ok ? 0 : 1;
}

static int agree(EVP_PKEY *mine, EVP_PKEY *theirs, uint8_t *out) {
    size_t n = 32;
    EVP_PKEY_CTX *c = mine ? EVP_PKEY_CTX_new(mine, NULL) : NULL;
    int ok = c && theirs && EVP_PKEY_derive_init(c) == 1 && EVP_PKEY_derive_set_peer(c, theirs) == 1 && EVP_PKEY_derive(c, out, &n) == 1 && n == 32;
    EVP_PKEY_CTX_free(c);
    return ok ? 0 : 1;
}

int32_t hero_keys_x_shared(const uint8_t *seed, size_t seed_len, const uint8_t *pub, size_t pub_len, uint8_t *out, size_t out_len) {
    if (seed_len != 32 || pub_len != 32 || out_len != 32) return 1;
    EVP_PKEY *mine = EVP_PKEY_new_raw_private_key(EVP_PKEY_X25519, NULL, seed, 32);
    EVP_PKEY *theirs = EVP_PKEY_new_raw_public_key(EVP_PKEY_X25519, NULL, pub, 32);
    int bad = agree(mine, theirs, out);
    EVP_PKEY_free(mine);
    EVP_PKEY_free(theirs);
    return bad;
}

/* A public key of P-256 from its point, 65 bytes uncompressed or 33 compressed. */
static EVP_PKEY *p256_public(const uint8_t *point, size_t len) {
    EVP_PKEY *k = NULL;
    OSSL_PARAM p[3];
    EVP_PKEY_CTX *c = EVP_PKEY_CTX_new_from_name(NULL, "EC", NULL);
    p[0] = OSSL_PARAM_construct_utf8_string(OSSL_PKEY_PARAM_GROUP_NAME, (char *)"prime256v1", 0);
    p[1] = OSSL_PARAM_construct_octet_string(OSSL_PKEY_PARAM_PUB_KEY, (void *)point, len);
    p[2] = OSSL_PARAM_construct_end();
    if (!c || EVP_PKEY_fromdata_init(c) != 1 || EVP_PKEY_fromdata(c, &k, EVP_PKEY_PUBLIC_KEY, p) != 1) k = NULL;
    EVP_PKEY_CTX_free(c);
    return k;
}

/* ECDSA of a digest of 32 bytes; `sig` is r and then s. */
int32_t hero_keys_p256_check(const uint8_t *pub, size_t pub_len, const uint8_t *digest, size_t digest_len, const uint8_t *sig, size_t sig_len) {
    if ((pub_len != 65 && pub_len != 33) || digest_len != 32 || sig_len != 64) return 1;
    int ok = 0, n = 0;
    unsigned char *der = NULL;
    ECDSA_SIG *s = ECDSA_SIG_new();
    BIGNUM *r = BN_bin2bn(sig, 32, NULL), *t = BN_bin2bn(sig + 32, 32, NULL);
    if (s && r && t && ECDSA_SIG_set0(s, r, t) == 1) { r = t = NULL; n = i2d_ECDSA_SIG(s, &der); }
    BN_free(r);
    BN_free(t);
    EVP_PKEY *k = p256_public(pub, pub_len);
    EVP_PKEY_CTX *c = k ? EVP_PKEY_CTX_new(k, NULL) : NULL;
    ok = c && n > 0 && EVP_PKEY_verify_init(c) == 1 && EVP_PKEY_verify(c, der, (size_t)n, digest, 32) == 1;
    EVP_PKEY_CTX_free(c);
    EVP_PKEY_free(k);
    OPENSSL_free(der);
    ECDSA_SIG_free(s);
    return ok ? 0 : 1;
}

/* A key of P-256 for one message: its public half, and what it shares with `pub`. */
int32_t hero_keys_p256_once(const uint8_t *pub, size_t pub_len, uint8_t *mine_out, size_t mine_len, uint8_t *shared, size_t shared_len) {
    if ((pub_len != 65 && pub_len != 33) || mine_len != 65 || shared_len != 32) return 1;
    size_t n = 0;
    EVP_PKEY *theirs = p256_public(pub, pub_len), *mine = theirs ? EVP_EC_gen("prime256v1") : NULL;
    int bad = !mine || EVP_PKEY_get_octet_string_param(mine, OSSL_PKEY_PARAM_PUB_KEY, mine_out, 65, &n) != 1 || n != 65 || agree(mine, theirs, shared);
    EVP_PKEY_free(mine);
    EVP_PKEY_free(theirs);
    return bad ? 1 : 0;
}

static uint32_t rot(uint32_t x, int n) { return (x << n) | (x >> (32 - n)); }
static uint32_t get(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static void put(uint8_t *p, uint32_t x) { p[0] = (uint8_t)x; p[1] = (uint8_t)(x >> 8); p[2] = (uint8_t)(x >> 16); p[3] = (uint8_t)(x >> 24); }
#define QUARTER(a, b, c, d) \
    a += b; d = rot(d ^ a, 16); c += d; b = rot(b ^ c, 12); a += b; d = rot(d ^ a, 8); c += d; b = rot(b ^ c, 7);

/* HChaCha20, which makes the key of XChaCha20-Poly1305 for one long nonce. */
static void one_key(const uint8_t *key, const uint8_t *nonce, uint8_t *out) {
    uint32_t x[16] = {0x61707865, 0x3320646e, 0x79622d32, 0x6b206574};
    for (int i = 0; i < 8; i++) x[4 + i] = get(key + 4 * i);
    for (int i = 0; i < 4; i++) x[12 + i] = get(nonce + 4 * i);
    for (int i = 0; i < 10; i++) {
        QUARTER(x[0], x[4], x[8], x[12]) QUARTER(x[1], x[5], x[9], x[13]) QUARTER(x[2], x[6], x[10], x[14]) QUARTER(x[3], x[7], x[11], x[15])
        QUARTER(x[0], x[5], x[10], x[15]) QUARTER(x[1], x[6], x[11], x[12]) QUARTER(x[2], x[7], x[8], x[13]) QUARTER(x[3], x[4], x[9], x[14])
    }
    for (int i = 0; i < 4; i++) { put(out + 4 * i, x[i]); put(out + 16 + 4 * i, x[12 + i]); }
    OPENSSL_cleanse(x, sizeof x);
}

int32_t hero_seal_close(const uint8_t *, size_t, const uint8_t *, size_t, const uint8_t *, size_t, const uint8_t *, size_t, uint8_t *, size_t);
int32_t hero_seal_open(const uint8_t *, size_t, const uint8_t *, size_t, const uint8_t *, size_t, const uint8_t *, size_t, uint8_t *, size_t);

int32_t hero_keys_close(const uint8_t *key, size_t key_len, const uint8_t *nonce, size_t nonce_len, const uint8_t *about, size_t about_len,
                        const uint8_t *text, size_t text_len, uint8_t *out, size_t out_len) {
    if (key_len != 32 || nonce_len != 24) return 1;
    uint8_t k[32], n[12] = {0};
    one_key(key, nonce, k);
    memcpy(n + 4, nonce + 16, 8);
    int32_t bad = hero_seal_close(k, 32, n, 12, about, about_len, text, text_len, out, out_len);
    OPENSSL_cleanse(k, sizeof k);
    return bad;
}

int32_t hero_keys_open(const uint8_t *key, size_t key_len, const uint8_t *nonce, size_t nonce_len, const uint8_t *about, size_t about_len,
                       const uint8_t *sealed, size_t sealed_len, uint8_t *out, size_t out_len) {
    if (key_len != 32 || nonce_len != 24) return 1;
    uint8_t k[32], n[12] = {0};
    one_key(key, nonce, k);
    memcpy(n + 4, nonce + 16, 8);
    int32_t bad = hero_seal_open(k, 32, n, 12, about, about_len, sealed, sealed_len, out, out_len);
    OPENSSL_cleanse(k, sizeof k);
    return bad;
}

/* AES in CFB with a first block of zeros, as OpenPGP uses it. */
int32_t hero_keys_cfb(const uint8_t *key, size_t key_len, int32_t close, const uint8_t *text, size_t text_len, uint8_t *out, size_t out_len) {
    const EVP_CIPHER *how = key_len == 32 ? EVP_aes_256_cfb128() : key_len == 24 ? EVP_aes_192_cfb128() : key_len == 16 ? EVP_aes_128_cfb128() : NULL;
    uint8_t zero[16] = {0};
    int n = 0;
    if (!how || text_len > INT_MAX || out_len != text_len) return 1;
    EVP_CIPHER_CTX *c = EVP_CIPHER_CTX_new();
    int ok = c && EVP_CipherInit_ex(c, how, NULL, key, zero, close) == 1 && (text_len == 0 || EVP_CipherUpdate(c, out, &n, text, (int)text_len) == 1)
        && (size_t)n == text_len;
    EVP_CIPHER_CTX_free(c);
    return ok ? 0 : 1;
}

/* The key wrap of RFC 3394: `out` is 8 bytes longer when it closes, and 8 shorter when it opens. */
int32_t hero_keys_wrap(const uint8_t *key, size_t key_len, int32_t close, const uint8_t *text, size_t text_len, uint8_t *out, size_t out_len) {
    const EVP_CIPHER *how = key_len == 32 ? EVP_aes_256_wrap() : key_len == 24 ? EVP_aes_192_wrap() : key_len == 16 ? EVP_aes_128_wrap() : NULL;
    int n = 0;
    if (!how || text_len % 8 != 0 || text_len < 16 || text_len > 4096 || out_len != (close ? text_len + 8 : text_len - 8)) return 1;
    uint8_t room[4096 + 16];
    EVP_CIPHER_CTX *c = EVP_CIPHER_CTX_new();
    if (c) EVP_CIPHER_CTX_set_flags(c, EVP_CIPHER_CTX_FLAG_WRAP_ALLOW);
    int ok = c && EVP_CipherInit_ex(c, how, NULL, key, NULL, close) == 1 && EVP_CipherUpdate(c, room, &n, text, (int)text_len) == 1 && (size_t)n == out_len;
    if (ok) memcpy(out, room, out_len);
    OPENSSL_cleanse(room, sizeof room);
    EVP_CIPHER_CTX_free(c);
    return ok ? 0 : 1;
}
