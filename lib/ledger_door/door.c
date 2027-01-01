// The signatures of a call to an app on a ledger, from AWS-LC: Ed25519 (FIPS 186-5), ML-DSA-65 (FIPS 204) and SHA-256. The same
// code as in lib/ledger/sign.c of blood_ledger, where it is checked against the vectors of NIST and Wycheproof.
// Every function gives 1 when all is well, and 0 when not.
#define BORINGSSL_PREFIX anomaly_awslc
#include <openssl/curve25519.h>
#include <openssl/digest.h>
#include <openssl/evp.h>
#include <openssl/mem.h>
#include <openssl/nid.h>
#include <openssl/sha.h>
#include <stdint.h>
#include <stdlib.h>

enum { ED_PUBLIC = 32, ED_SIG = 64, ML_PUBLIC = 1952, ML_SIG = 3309 };

typedef struct { uint8_t ed_public[32], ed_secret[64]; EVP_PKEY *ml; } Keys;

int64_t ledger_door_open(const uint8_t *seed, size_t n) {
    if (n != 64) return 0;
    Keys *k = calloc(1, sizeof *k);
    if (!k) return 0;
    ED25519_keypair_from_seed(k->ed_public, k->ed_secret, seed);
    k->ml = EVP_PKEY_pqdsa_new_raw_private_key(NID_MLDSA65, seed + 32, 32);
    if (!k->ml) { OPENSSL_cleanse(k, sizeof *k); free(k); return 0; }
    return (int64_t)(intptr_t)k;
}

void ledger_door_close(int64_t h) {
    Keys *k = (Keys *)(intptr_t)h;
    if (!k) return;
    EVP_PKEY_free(k->ml);
    OPENSSL_cleanse(k, sizeof *k);
    free(k);
}

int32_t ledger_door_public(int64_t h, uint8_t *ed, size_t ed_n, uint8_t *ml, size_t ml_n) {
    Keys *k = (Keys *)(intptr_t)h;
    if (!k || ed_n != ED_PUBLIC || ml_n != ML_PUBLIC) return 0;
    for (int i = 0; i < 32; i++) ed[i] = k->ed_public[i];
    size_t n = ml_n;
    return EVP_PKEY_get_raw_public_key(k->ml, ml, &n) == 1 && n == ML_PUBLIC;
}

// Both signatures, one after the other.
int32_t ledger_door_sign(int64_t h, const uint8_t *m, size_t n, uint8_t *out, size_t out_n) {
    Keys *k = (Keys *)(intptr_t)h;
    if (!k || out_n != ED_SIG + ML_SIG || ED25519_sign(out, m, n, k->ed_secret) != 1) return 0;
    EVP_MD_CTX c;
    EVP_MD_CTX_init(&c);
    size_t len = ML_SIG;
    int ok = EVP_DigestSignInit(&c, NULL, NULL, NULL, k->ml) == 1 && EVP_DigestSign(&c, out + ED_SIG, &len, m, n) == 1 && len == ML_SIG;
    EVP_MD_CTX_cleanup(&c);
    return ok;
}

// Whether both are right: a signature is looked at before it goes out.
int32_t ledger_door_check(const uint8_t *ed, size_t ed_n, const uint8_t *ml, size_t ml_n, const uint8_t *m, size_t n, const uint8_t *sig, size_t sig_n) {
    if (ed_n != ED_PUBLIC || ml_n != ML_PUBLIC || sig_n != ED_SIG + ML_SIG || ED25519_verify(m, n, sig, ed) != 1) return 0;
    EVP_PKEY *p = EVP_PKEY_pqdsa_new_raw_public_key(NID_MLDSA65, ml, ml_n);
    if (!p) return 0;
    EVP_MD_CTX c;
    EVP_MD_CTX_init(&c);
    int ok = EVP_DigestVerifyInit(&c, NULL, NULL, NULL, p) == 1 && EVP_DigestVerify(&c, sig + ED_SIG, ML_SIG, m, n) == 1;
    EVP_MD_CTX_cleanup(&c);
    EVP_PKEY_free(p);
    return ok;
}

int32_t ledger_door_hash(const uint8_t *m, size_t n, uint8_t *out, size_t out_n) {
    if (out_n != 32) return 0;
    SHA256(m, n, out);
    return 1;
}
