# azure-opentofu-fileserver (tofuparty)

![OpenTofu](https://img.shields.io/badge/IaC-OpenTofu%20%2F%20Terraform-FFDA18?logo=opentofu&logoColor=black)
![Azure](https://img.shields.io/badge/Cloud-Microsoft%20Azure-0078D4?logo=microsoftazure&logoColor=white)
![PowerShell](https://img.shields.io/badge/Automation-PowerShell-5391FE?logo=powershell&logoColor=white)

> **Basis & Credits:** Basiert auf dem OpenTofu-Azure-Stack [gretel/tofuparty (Branch `azure`)](https://github.com/gretel/tofuparty/tree/azure) meines Dozenten, erweitert um ein eigenes PowerShell-Deployment-Skript (`Deploy-Tofuparty.ps1`) mit `-WhatIf`-Unterstützung, Azure-CLI-Prüfung und automatisierter Plan-/Apply-/Destroy-Steuerung.

### Schnellstart über PowerShell (`Deploy-Tofuparty.ps1`)

```powershell
# Infrastruktur-Plan prüfen (Änderungen vorab ansehen)
.\Deploy-Tofuparty.ps1 -Action Plan -Location francecentral

# Bereitstellung starten (mit -WhatIf simulierbar)
.\Deploy-Tofuparty.ps1 -Action Apply -Location francecentral -NamePrefix copyparty-jan

# Alle Azure-Ressourcen wieder sauber entfernen (Kostenkontrolle)
.\Deploy-Tofuparty.ps1 -Action Destroy -NamePrefix copyparty-jan
```

---

## Original-Architektur & Details

A private file server you can upload to from a browser and mount in Finder.

One Linux container running [copyparty](https://github.com/9001/copyparty) on
Azure Container Apps, with its files on an Azure Files share so they survive
restarts. HTTPS comes from the free `*.azurecontainerapps.io` hostname, so there
is no domain to buy, no certificate to renew and no load balancer to configure.

```
Browser / Finder
      │  HTTPS (Microsoft-managed certificate)
      ▼
Azure Container Apps  ──►  copyparty container
      │                          │
      │                          ▼
      │                    Azure Files share  (mounted at /w, your files)
      ▼
Azure Key Vault  (the two passwords)
```

## What it costs

Container Apps bills per second while a replica is running, and the monthly free
grant on a personal deployment like this normally covers it. The storage account
is the reliable line item: pennies per GB per month for locally-redundant
Standard storage. Key Vault is billed per 10,000 operations and stays near zero
at this volume.

The container runs one replica at a time (`min_replicas = 1`) so the database and
file index stay warm and Finder mounts do not wait on a cold start.

## Before you start

- **OpenTofu 1.6 or newer** (`tofu version`).
- **Azure CLI, logged in**: run `az login`, after which `az account show` should
  print your subscription. OpenTofu deploys to whatever subscription the CLI is
  pointing at.
- **The `Microsoft.App` resource provider registered**. Most subscriptions have
  it already; if not, register it once and wait a minute:

  ```
  az provider register -n Microsoft.App --wait
  ```

## Deploy

```
tofu init
tofu apply
```

That is the whole procedure: there is no state passphrase to create, no secret to
paste in, and no variable you have to supply. Every input has a working default.

The first apply takes a few minutes. The container image pull and the first
copyparty start dominate; the rest is Azure creating the environment.

## Get the logins

```
tofu output admin_login
tofu output consumer_login
```

Each prints the URL, username and password. Open the URL in a browser and log in
as `admin`.

The passwords are generated during the apply and stored in Key Vault. `tofu
output` is the easy way to read them back; they are also in the vault if you need
them without OpenTofu.

## Mount it in Finder

copyparty serves WebDAV on the same URL as the web interface, so the share mounts
as a normal volume.

1. In Finder press ⌘K (**Go → Connect to Server**).
2. Enter the URL from `tofu output -raw app_url`, for example
   `https://copyparty-demo-abc123.jollycoast-8f82f861.swedencentral.azurecontainerapps.io/`.
3. Log in as `admin`, or as `consumer` for day-to-day use.

Finder writes its metadata files (`._*`, `.DS_Store`) and copyparty rejects them
by default with `423 Locked`, so the share stays clean. That rejection is
deliberate; nothing is broken.

## Accounts

Two accounts are created, both with generated passwords held in Key Vault.

- `admin` — read, write, move and delete everything on `/w`.
- `consumer` — read and write, but **cannot delete or move**. A delete attempt
  from Finder fails, which is the point: a mis-drag cannot erase a file.
  The escape hatch is copyparty's *unpost* tab: sign in as `consumer`, open the
  unpost view, and remove files this account uploaded itself. Anyone else's
  files are untouchable.

The share is closed to anonymous visitors. Every request needs one of the two
logins, over the browser and over WebDAV alike.

Server logs are kept in a hidden `/.logs` volume that only `admin` can see.

To add an account: add a `random_password`, a `azurerm_key_vault_secret`, a
`secret` block plus an `env` block in `containerapp.tf`, and an `-a` entry in
`local.copyparty_argv`.

## How the passwords stay out of the config

Container Apps can pull a secret straight out of Key Vault, and copyparty needs
its passwords *inside* the `-a user:password` argument. The two fit together
because copyparty expands `${VAR}` from the environment in its own argv at
startup:

```
secret block   admin-pw = versionless Key Vault reference
  → Container Apps resolves it with the user-assigned identity
    → injected into the container as the environment variable ADMIN_PW
      → copyparty expands it out of "-a admin:${ADMIN_PW}"
```

Neither password appears in the command line nor as a plaintext environment
variable. The identity gets only `Get` and `List` on the vault; the identity
running `tofu` gets `Get`/`Set`/`List`/`Delete` so it can write the secrets during
the same apply.

Two consequences worth knowing:

- **A rotated password needs a new revision.** The references are versionless, so
  a new secret version is only read when the container restarts. Run `tofu apply`
  (or `az containerapp revision restart`) afterwards.
- **The generated values are still in the state file.** Key Vault keeps them out
  of the container configuration, not out of state, because OpenTofu has to be
  able to write them. Treat `terraform.tfstate` as a secret file; it is
  git-ignored.

## Common problems

- **`database is locked` in the container log, and the revision never goes
  healthy.** SQLite locking does not work over SMB. copyparty's databases
  therefore live on the container's local disk (`/cfg`), not on the share, via
  `--shr-db` and `--dbpath`. The databases are only indexes; every actual file is
  on the share. If you remove those flags the app will crash on first start.
- **A wrong password or a forbidden delete returns 403.** That is the expected
  answer, and the write did not happen.
- **`--shr` must be a bare name.** copyparty refuses to start if `--shr` contains
  a slash (`config error: --shr must be the name of a virtual toplevel directory`).
  Hence `share`, not `/share`.
- **The log directory holds one plaintext file per day.** It is written with
  `--rlo no` so restarts append instead of creating `.1`, `.2`, `.3` copies; a
  compressed log cannot be appended to, which is why it is not `.xz`.
- **`tofu apply` fails creating the Key Vault because the name is taken.** A
  previous vault was destroyed but is in its 7-day soft-delete window. Release
  the old name with `az keyvault purge -n <vault-name>`, or just apply again: the
  name suffix is random and a fresh one will usually be chosen.
- **The first start after an apply refuses uploads for a few seconds.** copyparty
  indexes the share before it accepts writes and logs `uploads temporarily
  blocked due to indexing`. It clears itself once the index catches up; an empty
  share takes a second, a large one a while.
- **Logs.** `az containerapp logs show -g copyparty-demo -n <app-name> --follow`,
  or the **Log stream** pane in the portal. The log command lives in the
  `containerapp` CLI extension; if `az` complains it is not installed, run
  `az extension add -n containerapp` once.

## Inspect and destroy

```
tofu plan          # show drift; expect "No changes" after an apply
tofu state list    # every managed resource
tofu destroy       # delete the whole stack
```

`tofu destroy` removes the resource group, the storage account **and the files in
it**. Take a copy of anything you want to keep first.

The Key Vault is soft-deleted rather than erased: its name stays reserved for
seven days. `az keyvault purge -n <vault-name>` releases it immediately, which
also keeps stale vaults from piling up against a subscription's quota.

## Files

- `versions.tf` — OpenTofu and provider version constraints.
- `provider.tf` — the `azurerm` provider.
- `variables.tf` — inputs, all with working defaults.
- `locals.tf` — derived names, the container URL and the full copyparty argument
  list.
- `secrets.tf` — the two generated passwords.
- `storage.tf` — resource group, storage account, Azure Files share.
- `keyvault.tf` — Key Vault, its two access policies and the password secrets.
- `containerapp.tf` — log workspace, Container Apps environment, mounted storage,
  the user-assigned identity and the app itself.
- `outputs.tf` — the URL and the two logins.

### Variables

All are optional; none has to be set.

- `location` — Azure region, default `swedencentral`.
- `name_prefix` — prefix for every resource name, default `copyparty-demo`.
- `share_quota_gb` — Azure Files share quota in GB, default `100`.
- `container_image` — container image, default `copyparty/ac:latest`.
- `container_port` — port copyparty listens on, default `3923`.
- `password_length` — length of generated passwords, default `24`.

Override with `TF_VAR_<name>` or `-var`. Changing `name_prefix` renames every
resource, so OpenTofu replaces the stack rather than updating it.

## Design notes

- **Why Container Apps.** It is the smallest Azure service that gives a container
  a public HTTPS endpoint with a managed certificate and a persistent file mount:
  no cluster, no load balancer, no certificate to renew. It also works on
  subscriptions where the App Service instance quota is zero, which a free-trial
  subscription is.
- **Why the reverse-proxy flags look fussy.** Container Apps terminates TLS and
  forwards from inside the environment, so copyparty has to read the real client
  IP from the `X-Forwarded-For` header and must be told which ranges are trusted
  proxies. `--xff-src` does **not** accept the documented `[lan]` shorthand — the
  container dies at startup with `OSError: illegal IP address string passed to
  inet_pton` — so `locals.tf` spells the private ranges out.
- **Why the databases are not on the share.** Azure Files speaks SMB, where
  SQLite's file locking is unreliable; copyparty fails with `database is locked`
  on startup. The index and the shares list live on local disk and are rebuilt
  from the share when the container starts. Losing them costs a re-index, never a
  file.
- **Why `min_replicas = 1`.** Scale-to-zero would tear down the local database
  with the replica and make the first request after idle a cold start. One warm
  replica is the right trade for a personal server.
- **`--daw` is off on purpose.** It makes every upload overwrite the file with
  the same name, which turns a confused client into silent data loss. Clients
  that send `x-oc-mtime`, Finder included, still edit in place.
- **Files are owned by root** on the share, because the container runs as root.
  Unlike the AWS deployment there is no uid 1000 to match.
- **No VPN.** Container Apps offers no sidecar-based mesh here, so there is no
  Tailscale equivalent. Reach the app on its public HTTPS URL; restrict
  `ingress` with `ip_security_restriction` if it must not be world-readable.
