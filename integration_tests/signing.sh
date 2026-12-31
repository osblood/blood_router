#!/usr/bin/env bash
# The signing keys of the running service: a person is made, approves keys, and those sign and encrypt. What comes out is
# checked by others too: hero_router in Rust, which is asked nothing that it would keep, and gpg.
set -euo pipefail
. "$(dirname "$0")/mac.sh"
BIN=$1 SERVICE=$2
# Where the keys are: KEYS=mac_secure_enclave does it all again with keys in the chip of a Mac.
KEYS=${KEYS:-software_vault}
good=0
s() { "$BIN" call "$SERVICE" signing "$@" 2>&1 || true; }
rust() { "$BIN" call hero_router signing "$@" 2>&1 || true; }
is() {
  if printf "%s" "$2" | python3 -c "
import json, sys
a = sys.stdin.read()
try: a = json.loads(a)
except ValueError: pass
sys.exit(0 if ($3) else 1)"; then good=$((good + 1)); echo "ok    $1"; else echo "WRONG $1: ${2:0:600}"; exit 1; fi
}
# js KEY VALUE ...: an object of texts; a value that starts with @ is JSON itself.
js() { python3 -c 'import json,sys
a=sys.argv[1:]; print(json.dumps({k:(json.loads(v[1:]) if v.startswith("@") else v) for k,v in zip(a[::2],a[1::2])}))' "$@"; }
req() { printf '{"req":%s}' "$(js "$@")"; }
get() { python3 -c "import json,sys; print(json.load(sys.stdin)$1)"; }
txt() { python3 -c 'import json,sys; sys.stdout.write(json.load(sys.stdin))'; }
b64() { printf %s "$1" | base64 -w0; }
MARK=$(date +%s%N)
LIGHT='@{"kdf_memory_kib":1024,"kdf_iterations":1,"kdf_parallelism":1}'

is "no master with that name" "$(s master_get '{"id":"test_none"}')" "a == 'error -32002: not found: master test_none'"
is "a person needs a passphrase" "$(s master_create "$(req label test_x kdf "$LIGHT")")" "a == 'error -32602: invalid input: passphrase must not be empty'"
M=$(s master_create "$(req label "test_$MARK" user_ids '@["Test Person <test@example.com>"]' passphrase 'test pass' kdf "$LIGHT")" | txt)
is "a person is made" "\"$M\"" "len(a) == 40 and a == a.upper()"
is "and is closed" "$(s master_get "{\"id\":\"$M\"}")" "a['status'] == 'active' and not a['has_unlocked_secret'] and a['public_fingerprint'].upper() == a['id'] and a['user_ids'] == ['Test Person <test@example.com>']"
is "a wrong passphrase" "$(s master_unlock "$(req id "$M" passphrase wrong)")" "a == 'error -32603: crypto failure: decryption failed: wrong passphrase or tampered envelope'"
K=$(s working_create "$(req master_id "$M" purpose sign provider $KEYS label "test_$MARK" tags '@["test_tag"]')" | txt)
is "a key waits" "$(s working_get "{\"id\":\"$K\"}")" "a['status'] == 'pending_approval' and a['provider'] == '$KEYS' and a['subkey_binding_armored'] == ''"
is "two keys have no one name" "$(s working_create "$(req master_id "$M" purpose sign provider $KEYS label " TEST_$MARK ")")" "a.startswith('error -32602: invalid input: a sign working key named')"
is "a key of a chip, on a machine without one" "$(s working_create "$(req master_id "$M" purpose sign provider pkcs11 label "test_p_$MARK")")$(s working_create "$(req master_id "$M" purpose sign provider software_test_only label "test_t_$MARK")")" "'provider failure: Pkcs11' in a and 'provider software_test_only is not permitted under production' in a"
enr() { s working_enrollment_list "{\"master_id\":\"$1\"}" | python3 -c "import json,sys; print([e['id'] for e in json.load(sys.stdin) if e['label'] == '$2'][0])"; }
E=$(enr "$M" "test_$MARK")
is "only an open master approves" "$(s working_approve "$(req enrollment_id "$E" confirm @true)")$(s working_approve "$(req enrollment_id "$E")")" "'master is locked; unlock it first' in a and 'approval requires explicit user confirmation' in a"
is "it opens" "$(s master_unlock "$(req id "$M" passphrase 'test pass' ttl_secs @600 reason test)")$(s master_get "{\"id\":\"$M\"}")" "a.startswith('true{') and '\"has_unlocked_secret\":true' in a.replace(': ', ':') and '\"unlock_ttl_secs\":600' in a.replace(': ', ':')"
is "and approves" "$(s working_approve "$(req enrollment_id "$E" confirm @true)")" "a is True"
is "once" "$(s working_approve "$(req enrollment_id "$E" confirm @true)")" "a == 'error -32602: invalid input: working key is not pending approval'"
W=$(s working_get "{\"id\":\"$K\"}"); FP=$(get "['subkey_fingerprint']" <<< "$W")
is "the key works, for a year" "$W" "a['status'] == 'active' and a['expires_at'][:4] > a['approved_at'][:4] and a['subkey_binding_armored'].startswith('-----BEGIN PGP SIGNATURE-----') and not a['guest']"
CERT=$(s master_certificate "{\"id\":\"$M\"}" | txt)

TEXT="a text of $MARK, with é"
SIGNED=$(s sign_request "$(req requested_fingerprint "$FP" purpose document payload_b64 "$(b64 "$TEXT")" reason test)")
is "it signs" "$SIGNED" "a['subkey_fingerprint'] == '$FP' and a['working_key_id'] == '$K' and a['purpose'] == 'document' and a['request_id'].startswith('req-')"
is "and ten times at once" "$(for i in $(seq 10); do s sign_request "$(req requested_fingerprint "$FP" purpose document payload_b64 "$(b64 "$i")")" & done; wait)" "a.count('BEGIN PGP SIGNATURE') == 10"
SIG=$(get "['signature_armored']" <<< "$SIGNED")
v() { req signature_armored "$SIG" payload_b64 "$(b64 "$2")" purpose "$3" certificate_armored "$1"; }
YES="a['cryptographically_valid'] and a['identity_valid'] and a['subkey_valid'] and a['not_expired'] and a['not_revoked'] and a['policy_accepted']"
is "the signature is good" "$(s sign_verify "$(v '' "$TEXT" document)")" "$YES and a['detail'] == 'allowed by policy'"
is "hero_router says so too" "$(rust sign_verify "$(v "$CERT" "$TEXT" document)")" "$YES"
same() { local x y; x=$(s "$2" "$3"); y=$(rust "$2" "$3"); is "$1" "$(printf '[%s,%s]' "$x" "$y")" "a[0] == a[1] and $4"; }
same "both of the same certificate" sign_verify "$(v "$CERT" "$TEXT" document)" "a[0]['cryptographically_valid']"
same "both of another text" sign_verify "$(v "$CERT" "$TEXT." document)" "not a[0]['cryptographically_valid'] and a[0]['subkey_valid']"
same "both of another purpose" sign_verify "$(v "$CERT" "$TEXT" order)" "'was made for purpose document, not order' in a[0]['detail']"
same "both of half a signature" sign_verify "$(req signature_armored "${SIG:0:200}" payload_b64 "$(b64 x)" purpose document certificate_armored "$CERT")" "not a[0]['identity_valid']"
p() { req person "$1" purpose "$2" payload "$3" signature "$SIG" certificate "$4"; }
same "both that this person signed" verify_for_person "$(p "$M" document "$TEXT" "$CERT")" "a[0] == {'ok': True, 'signer': '$FP'.upper(), 'reason': ''}"
same "both not for that" verify_for_person "$(p "$M" order "$TEXT" "$CERT")" "a[0]['reason'] == 'signed for purpose document, not order'"
same "both not that text" verify_for_person "$(p "$M" document other "$CERT")" "a[0]['reason'] == 'the signature does not verify over the payload'"
same "both not that person" verify_for_person "$(p "${M:0:39}$([ "${M:39}" = 0 ] && echo 1 || echo 0)" document "$TEXT" "$CERT")" "'the certificate is not person' in a[0]['reason']"
is "a person of here needs no certificate" "$(s verify_for_person "$(p "$M" document "$TEXT" '')")" "a['ok']"
is "somebody without rights of a key" "$(s sign_request "$(req requested_fingerprint "${FP:0:38}00" purpose document payload_b64 "$(b64 x)")")" "a == 'error -32002: not found: no active working key available for this request'"

# gpg has a folder of its own here, and never sees that of this account.
# Short: the socket of its agent is in it, and macOS takes 103 letters for that.
export GNUPGHOME=$(cd ../target && pwd)/gpg_${KEYS:0:3}
mkdir -p "$GNUPGHOME"; chmod 700 "$GNUPGHOME"
# The salt in a signature is no text, and gpg prints it.
g() { gpg --batch --quiet --no-tty --trust-model always "$@" 2>&1 | iconv -c -t utf-8; }
D=$GNUPGHOME/$MARK; mkdir "$D"
printf %s "$CERT" > "$D/cert.asc"; printf %s "$TEXT" > "$D/text"; printf %s "$SIG" > "$D/text.asc"
g --import "$D/cert.asc" > /dev/null
is "gpg knows the person and the key" "$(g --with-colons --fingerprint --fingerprint --list-keys "$M")" "'fpr:::::::::$M:' in a and 'fpr:::::::::$FP:'.upper().replace('FPR', 'fpr') in a and 'Test Person <test@example.com>' in a"
is "gpg finds the signature good" "$(g --status-fd 1 --verify "$D/text.asc" "$D/text" || true)" "'[GNUPG:] VALIDSIG ' + '$FP'.upper() in a and 'GOODSIG' in a"
printf %s "$TEXT." > "$D/other"
is "and bad for another text" "$(g --status-fd 1 --verify "$D/text.asc" "$D/other" || true)" "'BADSIG' in a"

EK=$(s working_create "$(req master_id "$M" purpose encrypt provider $KEYS label "test_e_$MARK")" | txt)
is "a key for messages" "$(s working_approve "$(req enrollment_id "$(enr "$M" "test_e_$MARK")" confirm @true)")" "a is True"
EFP=$(s working_get "{\"id\":\"$EK\"}" | get "['subkey_fingerprint']")
LONG=$(python3 -c "print('$TEXT ' * 900)")
C=$(s encrypt "$(req recipient_fingerprints "@[\"$EFP\"]" payload_b64 "$(b64 "$LONG")")")
is "it is encrypted, and opens again" "$(s decrypt "$(req ciphertext_b64 "$(get "['ciphertext_b64']" <<< "$C")" reason test)" | txt | base64 -d | cmp - <(printf %s "$LONG") && echo '"same"')" "a == 'same'"
s master_certificate "{\"id\":\"$M\"}" | txt > "$D/cert2.asc"; g --import "$D/cert2.asc" > /dev/null
printf %s "$LONG" > "$D/long"
for how in zip zlib none; do
  g --armor --compress-algo $how --recipient "$EFP!" --output "$D/$how.asc" --encrypt "$D/long" > /dev/null
  is "a message of gpg opens, compressed with $how" "$(s decrypt "$(req ciphertext_b64 "$(base64 -w0 "$D/$how.asc")" requested_fingerprint "$EFP")" | txt | base64 -d | cmp - "$D/long" && echo '"same"')" "a == 'same'"
done
is "gpg sees for whom ours is" "$(get "['ciphertext_b64']" <<< "$C" | base64 -d > "$D/ours.asc"; g --status-fd 1 --list-packets "$D/ours.asc" || true)" "'keyid ' + '$EFP'[-16:].upper() in a and 'encrypted data packet' in a"
is "a key that signs reads nothing" "$(s decrypt "$(req ciphertext_b64 "$(get "['ciphertext_b64']" <<< "$C")" requested_fingerprint "$FP")")" "a == 'error -32001: authentication failed: ciphertext is not addressed to the requested key'"

Q=$(s signing_request_create "$(req requested_fingerprint "$FP" purpose git_tag payload_b64 "$(b64 "$TEXT")" description test_)" | txt)
is "a request waits" "$(s signing_request_get "{\"id\":\"$Q\"}")$(s signing_request_list '{"status":"pending"}' | grep -c "$Q")" "'pending' in a and a.endswith('1')"
is "is said yes to, once" "$(s signing_request_approve "$(req request_id "$Q")" | get "['purpose']")$(s signing_request_approve "$(req request_id "$Q")")" "a.startswith('git_tag') and 'is not pending (status fulfilled)' in a"

is "the usual policy is that of hero_router" "$(printf '[%s,%s]' "$(s policy_get '{"profile":"test_none"}')" "$(rust policy_get '{"profile":"test_none"}')")" "a[0] == a[1]"
is "a policy says no" "$(s policy_set_local "$(req profile test_policy policy_json '{"operations":{"document":{"allow":false}}}')")$(s sign_request "$(req profile test_policy requested_fingerprint "$FP" purpose document payload_b64 "$(b64 x)")")" "a == 'trueerror -32603: policy violation: operation document denied by policy'"
is "and is signed" "$(s policy_sign "$(req profile test_policy master_id "$M")" | txt)" "a['version'] == 2 and len(a['signature_hex']) == 128 and a['signed_by_fingerprint'].upper() == '$M'"
is "nobody pushes one from here" "$(s policy_push "$(req policy_json '{}')")" "'policy_push is for remote peers' in a"

# A second device of the same person: here it is this same Hero.
R=$(s working_enroll_remote "$(req certificate "$CERT" label "test_r_$MARK")")
RFP=$(get "['sign_fingerprint']" <<< "$R"); RID=$(get "['working_id']" <<< "$R"); ENR=$(get "['enrollment']" <<< "$R")
soon() { date -u -d "+$1 seconds" +%Y-%m-%dT%H:%M:%SZ; }
is "not in the past, and not for ever" "$(s working_approve_remote "$(req master "$M" enrollment "$ENR" expires_at 2020-01-01T00:00:00Z)")$(s working_approve_remote "$(req master "$M" enrollment "$ENR" expires_at "$(soon 40000000)")")" "'expires_at is in the past' in a and '365 days at most' in a"
is "an enrollment that somebody changed" "$(s working_approve_remote "$(req master "$M" enrollment "${ENR/\"source_device\":\"/\"source_device\":\"ab}" expires_at "$(soon 3000)")")" "'proof of possession does not verify' in a"
is "a guest has an hour" "$(s working_approve_remote "$(req master "$M" enrollment "$ENR" expires_at "$(soon 4000)" guest @true)")" "'one hour at most' in a"
CERT=$(s working_approve_remote "$(req master "$M" enrollment "$ENR" expires_at "$(soon 3000)" guest @true)" | get "['certificate']")
is "with the certificate the key works" "$(s working_activate_guest "$(js certificate "$CERT")")" "a['working_ids'] == ['$RID'] and a['sign_fingerprint'] == '$RFP'"
is "as a guest" "$(s working_get "{\"id\":\"$RID\"}")" "a['guest'] and a['status'] == 'active' and a['master_id'] == 'remote:' + '$M'.lower()"
SIG=$(s sign_request "$(req requested_fingerprint "$RFP" purpose order payload_b64 "$(b64 "$TEXT")")" | get "['signature_armored']")
same "both that a guest orders" verify_for_person "$(p "$M" order "$TEXT" "$CERT")" "a[0]['ok']"
SIG=$(s sign_request "$(req requested_fingerprint "$RFP" purpose document payload_b64 "$(b64 "$TEXT")")" | get "['signature_armored']")
same "both that it signs no document" verify_for_person "$(p "$M" document "$TEXT" "$CERT")" "a[0]['reason'] == 'guest key: purpose not allowed'"

SIG=$(get "['signature_armored']" <<< "$SIGNED")
is "a key is taken back" "$(s working_revoke "$(req id "$K" reason replaced)")$(s working_get "{\"id\":\"$K\"}" | get "['status']")" "a.strip() == 'truerevoked'"
CERT=$(s master_certificate "{\"id\":\"$M\"}" | txt)
same "both see that" sign_verify "$(v "$CERT" "$TEXT" document)" "a[0]['cryptographically_valid'] and not a[0]['not_revoked']"
is "and it signs no more" "$(s sign_request "$(req requested_fingerprint "$FP" purpose document payload_b64 "$(b64 x)")")" "a == 'error -32001: authorization denied: working key $FP is revoked'"

is "a copy needs a good secret" "$(s master_export "$(req id "$M" secret short)")" "'at least 12 characters' in a"
COPY=$(s master_export "$(req id "$M" secret 'test secret of a copy')" | txt)
is "a copy is hard to guess" "$COPY" "a['kdf'] == {'memory_kib': 262144, 'iterations': 4, 'parallelism': 4} and a['master_id'] == '$M'"
is "a closed master" "$(s master_lock "{\"id\":\"$M\"}")$(s master_export "$(req id "$M" secret 'test secret of a copy')")" "a.startswith('true') and 'give its passphrase' in a"
is "a person goes in two steps" "$(s master_purge "{\"id\":\"$M\"}")$(s master_delete "{\"id\":\"$M\"}")$(s master_purge "{\"id\":\"$M\"}")$(s master_get "{\"id\":\"$M\"}")" "'must be retired or pending purge' in a and 'truetrue' in a and a.endswith('not found: master $M')"
is "and comes back from the copy" "$(s master_import "$(req envelope_b64 "$COPY" secret 'wrong secret of it')")$(s master_import "$(req envelope_b64 "$COPY" secret 'test secret of a copy')")" "'wrong passphrase' in a and a.endswith('\"$M\"')"
WORDS="legal winner thank year wave sausage worth useful legal winner thank yellow"
is "words that are none" "$(s master_import_mnemonic "$(req mnemonic "$WORDS x" passphrase x kdf "$LIGHT")")" "a == 'error -32602: invalid input: not a valid BIP39 phrase (word list or checksum)'"
N=$(s master_create_mnemonic "$(req label "test_w_$MARK" passphrase x kdf "$LIGHT")")
NID=$(get "['id']" <<< "$N")
is "a person of twelve words" "$N" "len(a['mnemonic'].split()) == 12"
away() { s master_delete "{\"id\":\"$1\"}"; s master_purge "{\"id\":\"$1\"}"; }
is "is the same person again" "$(away "$NID" | tr -d '\n')$(s master_import_mnemonic "$(req mnemonic "$(get "['mnemonic'].upper()" <<< "$N")" passphrase y kdf "$LIGHT")")" "a == 'truetrue\"$NID\"'"

same "both of a secret for a copy" key_copy_check "$(req user_key "$M" secret 'test secret of a copy')" "len(a[0]) == 64"
is "six words" "$(s key_copy_secret_make)" "len(a.split()) == 6"
is "all of it is in the log" "$(s signing_audit_list '{"limit":400}')" "{'master_create', 'working_create', 'working_approve', 'sign', 'encrypt', 'decrypt', 'policy_sign', 'working_revoke', 'master_purge'} <= {e['operation'] for e in a}"
is "which nobody changed" "$(s signing_audit_verify)" "a is True"
is "nothing goes without a yes" "$(s signing_reset_all "$(req confirm @false)")" "'requires explicit confirmation' in a"

# Keys for chains. The transaction is written here byte by byte, and openssl looks at what is signed.
near() { python3 - "$@" <<'PY'
import base64, hashlib, hmac, struct, subprocess, sys
A = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz"
def un58(x):
    n = 0
    for c in x: n = n * 58 + A.index(c)
    return b"\0" * (len(x) - len(x.lstrip("1"))) + n.to_bytes((n.bit_length() + 7) // 8, "big")
def to58(b):
    n, out = int.from_bytes(b, "big"), ""
    while n: n, r = divmod(n, 58); out = A[r] + out
    return "1" * (len(b) - len(b.lstrip(b"\0"))) + out
def said(x): return struct.pack("<I", len(x)) + x.encode()
def public(seed):
    der = bytes.fromhex("302e020100300506032b657004220420") + seed
    return subprocess.run(["openssl", "pkey", "-inform", "DER", "-pubout", "-outform", "DER"], input=der, capture_output=True, check=True).stdout[-32:]
what, *a = sys.argv[1:]
if what == "tx":  # key, account, action
    key = un58(a[0].split(":")[1])
    acts = {"pay": b"\x03" + (5).to_bytes(16, "little"), "all": b"\x05\0" + b"\1" * 32 + bytes(8) + b"\1"}
    print(base64.b64encode(said(a[1] or key.hex()) + b"\0" + key + struct.pack("<Q", 7) + said("token.near") + b"\3" * 32 + struct.pack("<I", 1) + acts[a[2]]).decode())
if what == "holds":  # key, payload, signature, folder
    import os
    os.makedirs(a[3], exist_ok=True)
    paths = [os.path.join(a[3], n) for n in ("near.key", "near.text", "near.sig")]
    for p, b in zip(paths, [bytes.fromhex("302a300506032b6570032100") + un58(a[0].split(":")[1]), hashlib.sha256(base64.b64decode(a[1])).digest(), base64.b64decode(a[2])]): open(p, "wb").write(b)
    r = subprocess.run(["openssl", "pkeyutl", "-verify", "-pubin", "-keyform", "DER", "-inkey", paths[0], "-rawin", "-in", paths[1], "-sigfile", paths[2]], capture_output=True, text=True)
    print("true" if r.returncode == 0 else "false")
if what == "words":  # the key of a phrase: BIP39, then m/44'/397'/0'
    i = hmac.new(b"ed25519 seed", hashlib.pbkdf2_hmac("sha512", a[0].encode(), b"mnemonic", 2048), hashlib.sha512).digest()
    for n in (44, 397, 0): i = hmac.new(i[32:], b"\0" + i[:32] + struct.pack(">I", n | 1 << 31), hashlib.sha512).digest()
    print("ed25519:" + to58(public(i[:32])))
PY
}
# Both refuse, with the same words.
refused() { is "$1" "$(s "$2" "$3")
$(rust "$2" "$3")" "len(set(a.splitlines())) == 1 and '$4' in a"; }
last8() { printf %s "${1: -8}"; }
C="test_c_$MARK" D="test_d_$MARK"
refused "both know no such key" chain_key_get '{"key":"test_none"}' "error -32002: not found: chain key test_none"
refused "both see that it is no key" chain_key_find '{"public_key":"ed25519:xyz0"}' "is not valid base58"
refused "both see that it is too short" chain_key_find '{"public_key":"ed25519:2NEpo7TZRRrLZSi2U"}' "is not a 32-byte ed25519 key"
is "a name without a space" "$(s chain_key_create "$(req label "a b" chain near protection box)")$(s chain_key_create "$(req label test_x chain tfchain protection box)")" "'may not contain whitespace' in a and 'error -32004: not implemented yet' in a"
R=$(s chain_key_create "$(req label "$C" chain near protection box)")
PUB=$(get "['key']['public_key']" <<< "$R")
is "a key for a chain" "$R" "a['key']['status'] == 'active' and a['key']['origin'] == 'generated' and a['mnemonic'] == ''"
is "that has its name for itself" "$(s chain_key_create "$(req label "$(tr a-z A-Z <<< "$C")" chain near protection box)")" "'already exists (active)' in a"
TX=$(near tx "$PUB" "" pay)
R=$(s chain_sign "$(req key "$C" kind near_transaction payload_b64 "$TX" reason test)")
is "it signs, and says what" "$R" "a['summary'].endswith('Transfer deposit=5') and 'receiver=token.near nonce=7' in a['summary']"
is "openssl accepts that" "$(near holds "$PUB" "$TX" "$(get "['signature_b64']" <<< "$R")" "$(dirname "$BIN")/test_folders/near")" "a is True"
is "openssl refuses it for another text" "$(near holds "$PUB" "$(near tx "$PUB" "" all)" "$(get "['signature_b64']" <<< "$R")" "$(dirname "$BIN")/test_folders/near")" "a is False"
is "not for another account" "$(s chain_sign "$(req key "$C" kind near_transaction payload_b64 "$(near tx "$PUB" alice.near pay)")")" "'signer is alice.near, but this key signs for' in a"
is "not what it cannot read" "$(s chain_sign "$(req key "$C" kind near_transaction payload_b64 "$(b64 'hello world, this is not borsh')")")$(s chain_sign "$(req key "$C" kind near_message payload_b64 "$TX")")" "'not a NEAR transaction: Unexpected length of input' in a and 'is phase 2' in a"
is "a key of the machine is not shown" "$(s chain_key_reveal "$(req key "$C" confirm "$(last8 "$PUB")")")" "'box service key without an owner' in a"
is "it gets tags and an account" "$(s chain_key_tag "$(req key "$C" add '@["x","y"]' remove '@["y"]')")$(s chain_key_set_account "$(req key "$C" account_id "a..b")")" "'\"x\"' in a and '\"y\"' not in a and 'redundant separator' in a"
R=$(s chain_key_create "$(req label "$D" chain near protection password password 'test pass 1' owner "$M" account_id test.near mnemonic @true)")
DPUB=$(get "['key']['public_key']" <<< "$R")
is "twelve words give the key that every wallet makes of them" "\"$(near words "$(get "['mnemonic']" <<< "$R")")\"" "a == '$DPUB'"
is "a password must be given, and right" "$(s chain_sign "$(req key "$D" kind near_transaction payload_b64 "$(near tx "$DPUB" test.near pay)")")$(s chain_sign "$(req key "$D" kind near_transaction payload_b64 "$(near tx "$DPUB" test.near pay)" password 'test pass 2')")" "'give its password' in a and 'wrong password for chain key' in a"
is "a key of a person does not give all away" "$(s chain_sign "$(req key "$D" kind near_transaction payload_b64 "$(near tx "$DPUB" test.near all)" password 'test pass 1')")" "'refuses AddKey(full access)' in a"
is "another password" "$(s chain_key_password_change "$(req key "$D" password 'test pass 1' new_password 'test pass 3')")$(s chain_sign "$(req key "$D" kind near_transaction payload_b64 "$(near tx "$DPUB" test.near pay)" password 'test pass 3')")" "a.startswith('true') and 'signature_b64' in a"
is "its owner may see it" "$(s chain_key_reveal "$(req key "$D" password 'test pass 3' confirm "$(last8 "$DPUB")")")" "a['secret'].startswith('ed25519:') and len(a['mnemonic'].split()) == 12"
for _ in 1 2 3 4 5; do W=$(s chain_key_reveal "$(req key "$D" password wrongwrong confirm "$(last8 "$DPUB")")"); done
is "five wrong ones, and it is closed" "$W$(s chain_key_reveal "$(req key "$D" password 'test pass 3' confirm "$(last8 "$DPUB")")")" "'it now refuses until' in a and 'refuses after too many wrong passwords' in a"
is "it leaves only for one who names it" "$(s chain_key_export "$(req key "$C" secret 'test secret of a key' confirm x)")" "'repeat the last 8 characters' in a"
ENV=$(s chain_key_export "$(req key "$C" secret 'test secret of a key' confirm "$(last8 "$PUB")")" | txt)
is "it is not here twice" "$(s chain_key_import_envelope "$(req envelope "$ENV" secret 'test secret of a key')")" "'this key is already held' in a"
is "an active key is not deleted" "$(s chain_key_delete "$(req key "$C" confirm "$(last8 "$PUB")")")" "'retire it first' in a"
is "one at rest is, after a week" "$(s chain_key_retire "{\"key\":\"$C\"}" > /dev/null; s chain_key_delete "$(req key "$C" confirm "$(last8 "$PUB")")")" "a['status'] == 'pending_purge'"
is "the envelope brings it back" "$(s chain_key_import_envelope "$(req envelope "$ENV" secret 'another secret')")$(s chain_key_import_envelope "$(req envelope "$ENV" secret 'test secret of a key')")" "'wrong password, or the sealed payload was altered' in a and '$PUB' in a and '\"x\"' in a"
is "and it signs as before" "$(near holds "$PUB" "$TX" "$(s chain_sign "$(req key "$C" kind near_transaction payload_b64 "$TX")" | get "['signature_b64']")" "$(dirname "$BIN")/test_folders/near")" "a is True"
is "the log is whole" "$(s signing_audit_verify)" "a is True"
is "nothing begins again while there are such keys" "$(s signing_reset_all "$(req confirm @false)")" "'requires explicit confirmation' in a"
# They go by themselves, a week from now.
for k in "$C $PUB" "$D $DPUB"; do s chain_key_retire "{\"key\":\"${k% *}\"}" > /dev/null; s chain_key_delete "$(req key "${k% *}" confirm "$(last8 "$k")")" > /dev/null; done
is "both are to go" "$(s chain_key_list '{"chain":"near"}')" "[k['status'] for k in a if '$MARK' in k['label']] == ['pending_purge'] * 2"

for w in $(s working_list '{"master_id":""}' | python3 -c "import json,sys; print(*[w['id'] for w in json.load(sys.stdin) if '$MARK' in w['label']])"); do s working_revoke "$(req id "$w" reason retired)" > /dev/null; s working_delete "{\"id\":\"$w\"}" > /dev/null; done
away "$M" > /dev/null; away "$NID" > /dev/null
is "what this made is gone" "$(s remote_master_remove "{\"fingerprint\":\"$M\"}")$(s working_list '{"master_id":""}' | grep -c "$MARK" || true)$(s master_list | grep -c "$MARK" || true)" "a == 'true00'"
echo "$good steps are good"
