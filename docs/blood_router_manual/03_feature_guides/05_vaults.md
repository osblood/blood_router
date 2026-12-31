# Isolated Vaults

Vaults let you separate personal, company, and project data on the same Hero without running multiple machines. Each vault defines a named set of Foundry and Git repositories; when an app works inside a vault, Blood Router routes its requests with that vault's ID (`X-VID` header or `?vid=` query parameter) so its data stays isolated.

## Opening the Vaults App

Launch the dedicated Vaults Navigator app:

```bash
hnav --app ~/hero/code/blood_router/services/hero_router/happs2/vaults
```

<!-- mdbooklet:image width="100%" align="center" caption="Figure 8: The Vaults app in Hero Navigator displaying the default 'This Hero' vault, Active/Archived filters, Contents inspector, and the New vault action." -->
![Vaults app in Hero Navigator](../img/08_vaults.png)

Every Hero begins with **This Hero** (`vid = 0`), the standard vault where apps work by default until you select another vault. Mail, messages, contacts, calendar, tasks, and notes always remain available in **This Hero**.

## Creating and Managing Vaults

1. **Create a vault:** Click **New vault**, enter a short name (letters, numbers, spaces/underscores), display label, and description, then attach one or more **Foundry** or **Git** repositories with optional `include` / `exclude` glob patterns.
2. **Preview before saving:** As you add repositories, the editor runs a live `vault_preview` check to show which collections and OSIS folders will appear — and blocks saving if two repositories claim conflicting paths.
3. **Inspect contents:** Click **Contents** on any vault card to open its detail view, see mapped repositories and app storage paths, or add another folder.
4. **Archive and restore:** Archiving hides a vault from everyday app pickers without touching any files. Switch to the **Archived** tab to restore it at any time.
5. **Remove safely:** Removing a vault deletes only its registry entry in the router; the underlying Foundry and Git folders remain untouched on disk.

## How Blood Router Stores Vault Metadata

Unlike the Rust `hero_router`, Blood Router never calls Foundry while resolving vault definitions — avoiding circular startup dependencies because Foundry itself relies on the router to boot:

- **Router-owned registry:** Vault definitions, repository mappings, and live `vault_watch` SSE notifications live in Blood Router's own SQLite database.
- **On-demand OSIS paths:** On an app's first call to `vault_osis`, Blood Router assigns its canonical location (`_osis/<category>/<instance>`) and lets the app initialize the repository in Foundry directly. More specific repository patterns take precedence over `*`.
- **Stable vault IDs:** Retired vault numbers (`vid`) and repository names are never recycled for later vaults, preventing stale app caches from writing into the wrong workspace.
- **Direct Foundry queries:** Methods that inspect live Foundry contents (`vault_foundry_*`, `vault_collections`) explicitly report that they are handled outside the router in `blood_router`; `vault_reset` clears vault registrations without deleting repositories.
