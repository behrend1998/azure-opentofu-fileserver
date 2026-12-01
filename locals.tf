locals {
  app_name = "${var.name_prefix}-${random_string.sa_suffix.result}"

  # Storage account names are lowercase alphanumeric, 3-24 chars, globally unique
  sa_name = substr(lower(replace(var.name_prefix, "/[^a-z0-9]/", "")), 0, 18)

  # Key Vault names are 3-24 alphanumeric+hyphen, must start with a letter
  kv_name = substr("${local.sa_name}kv${random_string.sa_suffix.result}", 0, 24)

  site_url = "https://${local.app_name}.${azurerm_container_app_environment.this.default_domain}/"

  # The passwords are referenced as $${...} so they are expanded by copyparty
  # from the environment at startup. Those env vars are Key Vault secrets,
  # so no password appears in the command line or in plaintext configuration.
  copyparty_argv = [
    "-v", "/w::rwmd,admin:rw,consumer:c,unp_who=3",
    "-v", "/w/.logs:.logs:rwmd,admin",
    "-a", "admin:$${ADMIN_PW}",
    "-a", "consumer:$${CONSUMER_PW}",
    "-e2ds", "-e2ts",
    "--no-robots",
    "--no-logues",
    "--no-readme",
    "--bup-ck", "no",
    "--put-ck", "no",
    "--vague-403",
    "-nih",
    "--z-off", "127.0.0.0/8",
    "--shr", "share",
    # The share is SMB, where SQLite locking is unreliable (copyparty dies with
    # "database is locked"). Keep the databases on the container's local disk;
    # they are only indexes, and files always live on the share.
    "--shr-db", "/cfg/shares.db",
    "--dbpath", "/cfg/.hist",
    "--site", local.site_url,
    "--forget-ip", "43200",
    "--unpost", "315360000",
    # Plaintext + append: a compressed log cannot be appended to, so each
    # restart would rewrite it and bump a new counter file on the SMB share.
    "-lo", "/w/.logs/cpp-%Y-%m-%d.txt",
    "--rlo", "no",
    # Container Apps terminates TLS and forwards from inside the environment,
    # so the client IP is the last X-Forwarded-For hop.
    # NB: --xff-src does NOT accept the documented "[lan]" keyword (copyparty
    # crashes in inet_pton at startup), so the private ranges are spelled out.
    "--xff-hdr", "x-forwarded-for",
    "--xff-src", "127.0.0.0/8,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,169.254.0.0/16,100.64.0.0/10",
    "--rproxy", "-1",
    "--xf-proto-fb", "https",
  ]

  tags = {
    Name = var.name_prefix
  }
}
