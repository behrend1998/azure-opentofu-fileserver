data "azurerm_client_config" "current" {}

resource "azurerm_key_vault" "this" {
  name                = local.kv_name
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tenant_id           = data.azurerm_client_config.current.tenant_id
  sku_name            = "standard"

  rbac_authorization_enabled = false

  # Soft delete is mandatory on new vaults. Leaving purge protection off keeps
  # `tofu destroy` + recreate workable: the name stays reserved for the
  # retention window, and `az keyvault purge` clears it.
  soft_delete_retention_days = 7
  purge_protection_enabled   = false

  tags = local.tags
}

# Access policies rather than RBAC: the deploying identity can write the
# secrets in the same apply, with no role-assignment propagation delay.
resource "azurerm_key_vault_access_policy" "deployer" {
  key_vault_id = azurerm_key_vault.this.id
  tenant_id    = data.azurerm_client_config.current.tenant_id
  object_id    = data.azurerm_client_config.current.object_id

  secret_permissions = ["Get", "Set", "List", "Delete", "Purge"]
}

resource "azurerm_key_vault_access_policy" "app" {
  key_vault_id = azurerm_key_vault.this.id
  tenant_id    = data.azurerm_client_config.current.tenant_id
  object_id    = azurerm_user_assigned_identity.this.principal_id

  secret_permissions = ["Get", "List"]
}

resource "azurerm_key_vault_secret" "admin" {
  name         = "admin-password"
  value        = random_password.admin.result
  key_vault_id = azurerm_key_vault.this.id

  depends_on = [azurerm_key_vault_access_policy.deployer]
}

resource "azurerm_key_vault_secret" "consumer" {
  name         = "consumer-password"
  value        = random_password.consumer.result
  key_vault_id = azurerm_key_vault.this.id

  depends_on = [azurerm_key_vault_access_policy.deployer]
}
