/* Keys in the Secure Enclave of a Mac: see enclave.blood. They are P-256, made and used inside the enclave; what we keep of one
   is its token, the private key as this enclave wrapped it, which no other machine opens. Nothing is put in a keychain. The
   tokens are those of hero_signing_lib in Rust, so a key of the one works in the other. Elsewhere there is no enclave: -1. */
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#ifdef __APPLE__
#include <Security/Security.h>
#include <openssl/bn.h>
#include <openssl/crypto.h>
#include <openssl/ecdsa.h>

/* What CryptoKit calls dataRepresentation. */
#define TOKEN CFSTR("toid")

static void let_go(CFTypeRef x) { if (x) CFRelease(x); }

static CFMutableDictionaryRef about(CFStringRef which) {
    CFMutableDictionaryRef d = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (!d) return NULL;
    CFDictionarySetValue(d, kSecAttrKeyType, kSecAttrKeyTypeECSECPrimeRandom);
    if (which) CFDictionarySetValue(d, kSecAttrKeyClass, which);
    return d;
}

static SecKeyRef key_of(const uint8_t *token, size_t len) {
    SecKeyRef k = NULL;
    CFDataRef t = CFDataCreate(NULL, token, (CFIndex)len);
    CFMutableDictionaryRef d = about(kSecAttrKeyClassPrivate);
    if (t && d) {
        CFDictionarySetValue(d, kSecAttrTokenID, kSecAttrTokenIDSecureEnclave);
        CFDictionarySetValue(d, TOKEN, t);
        k = SecKeyCreateWithData(t, d, NULL);
    }
    let_go(d);
    let_go(t);
    return k;
}

/* A new key: its point (65 bytes) and its token. Gives the length of the token. `always`: it also works behind a locked screen,
   from the first login after a start. */
int32_t hero_keys_enclave_make(int32_t always, uint8_t *point, size_t point_len, uint8_t *token, size_t token_len) {
    int32_t n = -1;
    if (point_len != 65) return -1;
    SecAccessControlRef may = SecAccessControlCreateWithFlags(NULL, always ? kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly : kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                                              kSecAccessControlPrivateKeyUsage, NULL);
    CFMutableDictionaryRef d = about(NULL), own = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    int bits = 256;
    CFNumberRef size = CFNumberCreate(NULL, kCFNumberIntType, &bits);
    SecKeyRef k = NULL, open = NULL;
    CFDictionaryRef says = NULL;
    CFDataRef p = NULL;
    if (may && d && own && size) {
        CFDictionarySetValue(own, kSecAttrIsPermanent, kCFBooleanFalse);
        CFDictionarySetValue(own, kSecAttrAccessControl, may);
        CFDictionarySetValue(d, kSecAttrKeySizeInBits, size);
        CFDictionarySetValue(d, kSecAttrTokenID, kSecAttrTokenIDSecureEnclave);
        CFDictionarySetValue(d, kSecPrivateKeyAttrs, own);
        k = SecKeyCreateRandomKey(d, NULL);
    }
    if (k) { open = SecKeyCopyPublicKey(k); says = SecKeyCopyAttributes(k); }
    if (open) p = SecKeyCopyExternalRepresentation(open, NULL);
    CFDataRef t = says ? CFDictionaryGetValue(says, TOKEN) : NULL;
    if (p && t && CFGetTypeID(t) == CFDataGetTypeID() && CFDataGetLength(p) == 65 && (size_t)CFDataGetLength(t) <= token_len) {
        memcpy(point, CFDataGetBytePtr(p), 65);
        n = (int32_t)CFDataGetLength(t);
        memcpy(token, CFDataGetBytePtr(t), (size_t)n);
    }
    let_go(p); let_go(says); let_go(open); let_go(k); let_go(size); let_go(own); let_go(d); let_go(may);
    return n;
}

/* ECDSA of a digest of 32 bytes; `sig` is r and then s, 32 bytes each. */
int32_t hero_keys_enclave_sign(const uint8_t *token, size_t token_len, const uint8_t *digest, size_t digest_len, uint8_t *sig, size_t sig_len) {
    int32_t bad = 1;
    if (digest_len != 32 || sig_len != 64) return 1;
    SecKeyRef k = key_of(token, token_len);
    CFDataRef d = CFDataCreate(NULL, digest, 32);
    CFDataRef s = k && d ? SecKeyCreateSignature(k, kSecKeyAlgorithmECDSASignatureDigestX962SHA256, d, NULL) : NULL;
    if (s) {
        const uint8_t *at = CFDataGetBytePtr(s);
        ECDSA_SIG *both = d2i_ECDSA_SIG(NULL, &at, CFDataGetLength(s));
        if (both && BN_bn2binpad(ECDSA_SIG_get0_r(both), sig, 32) == 32 && BN_bn2binpad(ECDSA_SIG_get0_s(both), sig + 32, 32) == 32) bad = 0;
        ECDSA_SIG_free(both);
    }
    let_go(s); let_go(d); let_go(k);
    return bad;
}

/* What the key shares with the point of another, 65 bytes. */
int32_t hero_keys_enclave_agree(const uint8_t *token, size_t token_len, const uint8_t *point, size_t point_len, uint8_t *shared, size_t shared_len) {
    int32_t bad = 1;
    if (point_len != 65 || shared_len != 32) return 1;
    SecKeyRef k = key_of(token, token_len), theirs = NULL;
    CFDataRef p = CFDataCreate(NULL, point, 65), out = NULL;
    CFMutableDictionaryRef d = about(kSecAttrKeyClassPublic);
    CFDictionaryRef none = CFDictionaryCreate(NULL, NULL, NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (k && p && d) theirs = SecKeyCreateWithData(p, d, NULL);
    if (theirs && none) out = SecKeyCopyKeyExchangeResult(k, kSecKeyAlgorithmECDHKeyExchangeStandard, theirs, none, NULL);
    if (out && CFDataGetLength(out) == 32) {
        memcpy(shared, CFDataGetBytePtr(out), 32);
        OPENSSL_cleanse((void *)CFDataGetBytePtr(out), 32);
        bad = 0;
    }
    let_go(out); let_go(theirs); let_go(none); let_go(d); let_go(p); let_go(k);
    return bad;
}
#else
int32_t hero_keys_enclave_make(int32_t always, uint8_t *point, size_t point_len, uint8_t *token, size_t token_len) { (void)always; (void)point; (void)point_len; (void)token; (void)token_len; return -1; }
int32_t hero_keys_enclave_sign(const uint8_t *a, size_t b, const uint8_t *c, size_t d, uint8_t *e, size_t f) { (void)a; (void)b; (void)c; (void)d; (void)e; (void)f; return -1; }
int32_t hero_keys_enclave_agree(const uint8_t *a, size_t b, const uint8_t *c, size_t d, uint8_t *e, size_t f) { (void)a; (void)b; (void)c; (void)d; (void)e; (void)f; return -1; }
#endif
