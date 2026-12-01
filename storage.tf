resource "azurerm_resource_group" "this" {
  name     = var.name_prefix
  location = var.location
  tags     = local.tags
}

# Storage account names must be globally unique
resource "random_string" "sa_suffix" {
  length  = 6
  upper   = false
  special = false
}

resource "azurerm_storage_account" "this" {
  name                = "${local.sa_name}${random_string.sa_suffix.result}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location

  account_tier             = "Standard"
  account_replication_type = "LRS"
  account_kind             = "StorageV2"

  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false

  # the Container Apps environment mounts the share over SMB with this key
  shared_access_key_enabled = true

  tags = local.tags
}

resource "azurerm_storage_share" "data" {
  name               = "data"
  storage_account_id = azurerm_storage_account.this.id
  quota              = var.share_quota_gb
}
