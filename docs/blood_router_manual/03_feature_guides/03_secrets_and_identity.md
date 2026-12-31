# Secrets, Signing, and Access

Blood Router is the trust anchor of your Hero: it protects API keys and passwords in an encrypted store, guards every RPC method with a closed-by-default access policy, manages OpenPGP and NEAR signing identities, and keeps SSH `authorized_keys` in sync.

## Encrypted Secrets Store

Open **Secrets** in the Router sidebar to inspect and manage every declared secret on your Hero.

<!-- mdbooklet:image width="100%" align="center" caption="Figure 5: The Secrets screen showing key metadata and set/not set badges. Secret values are never fetched in bulk and remain hidden until explicitly revealed or copied." -->
![Encrypted Secrets view in Hero Router](../img/05_secrets.png)

### How Secrets Are Protected

- **Encryption:** Every secret value is encrypted with **ChaCha20-Poly1305** via the system OpenSSL 3 library (`libcrypto`).
- **Master key file:** The encryption key is stored beside the SQLite database in `<database>.key` with strict owner-only permissions (`0600`). On macOS, the key is additionally sealed to the Mac's **Secure Enclave**, meaning raw database copies cannot be decrypted on another machine. If the key file is lost, the store stays locked and Blood Router will never silently overwrite it with a new key.
- **No bulk exposure:** The list view only returns key names, descriptions, and `set` / `not set` status. Individual values are decrypted on demand when you reveal or copy a key, and every access is recorded in the secret audit log.
- **Browser unlock codes:** Accessing secret values over the local HTTP door requires a short-lived unlock code valid for 10 minutes in a single browser session.

### Backups and Cross-Hero Sharing

- **Encrypted export & import (`Backup…`):** Export secrets to a passphrase-encrypted archive (compatible with `hero_router`) before migrating machines — especially on macOS where Secure Enclave sealing ties `<database>.key` to one device. Imports run inside a single database transaction (all-or-nothing) and refuse archives requesting more than 10 million KDF rounds to prevent denial-of-service.
- **Sharing across your Heroes (`Shared with…`):** When running as `hero_router`, secrets can be shared with other Heroes belonging to the same person: the group key travels over a sealed channel while encrypted payloads sync through a dedicated Foundry repository.

## Signing Identities and SSH Keys

- **Signing (`Signing` sidebar):** Manages local OpenPGP master identities, vault work keys (stored in the software vault or macOS Secure Enclave), message signing/verification, `gpg`-compatible encryption/decryption, device-bonding QR/key approvals, and NEAR blockchain transaction review before signing. Sealed cross-Hero key requests use hybrid post-quantum key exchange (X25519 + ML-KEM-768).
- **SSH keys (`SSH keys` sidebar):** Manages authorized SSH public keys. As a safety guard, only the active `hero_router` instance writes to `~/.ssh/authorized_keys`; side-by-side test instances refuse writes so they cannot clobber keys managed by the primary router.

## Caller Roles and Closed-by-Default Access

Every incoming RPC call is checked by `may_call` (for local callers) or `may_from_afar` (for remote Heroes). **New methods are closed by default** until explicitly opened or granted.

<!-- mdbooklet:avoid-break-start -->
| Caller Role | Who holds it | What they may call |
|---|---|---|
| `box` | Local processes on this Hero machine | Full access to all local methods |
| `admin` | Keys listed in `ADMINS` or granted admin status via invite | Full administrative access |
| `peer` | Remote Heroes with explicit rules in *Access → Keys* | Only the specific services, domains, and methods granted to their key |
| `stranger` | Unauthenticated or unrecognized callers | Denied (except public `sessions` handshake on the local socket) |
<!-- mdbooklet:avoid-break-end -->

Review your own node's public key, admins, invites, and ACL users anytime under **Access → This router**, **Keys**, and **ACL Users**.
