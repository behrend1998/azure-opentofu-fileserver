resource "azurerm_log_analytics_workspace" "this" {
  name                = local.app_name
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = local.tags
}

resource "azurerm_container_app_environment" "this" {
  name                       = local.app_name
  resource_group_name        = azurerm_resource_group.this.name
  location                   = azurerm_resource_group.this.location
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id
  logs_destination           = "log-analytics"
  tags                       = local.tags

  # Azure reports the default Consumption profile back, so it has to be
  # declared here or every plan shows a diff.
  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
    minimum_count         = 0
    maximum_count         = 0
  }
}

# Pre-created so its access policy can exist before the first revision starts;
# a revision that cannot read the Key Vault secrets fails to provision.
resource "azurerm_user_assigned_identity" "this" {
  name                = local.app_name
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tags                = local.tags
}

resource "azurerm_container_app_environment_storage" "data" {
  name                         = "data"
  container_app_environment_id = azurerm_container_app_environment.this.id
  account_name                 = azurerm_storage_account.this.name
  share_name                   = azurerm_storage_share.data.name
  access_key                   = azurerm_storage_account.this.primary_access_key
  access_mode                  = "ReadWrite"
}

resource "azurerm_container_app" "this" {
  name                         = local.app_name
  resource_group_name          = azurerm_resource_group.this.name
  container_app_environment_id = azurerm_container_app_environment.this.id
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  tags                         = local.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.this.id]
  }

  ingress {
    external_enabled = true
    target_port      = var.container_port
    traffic_weight {
      percentage      = 100
      latest_revision = true
    }
  }

  # Referenced from the copyparty argv as ${ADMIN_PW} / ${CONSUMER_PW}, so no
  # password appears in the command line or in a plaintext app setting.
  secret {
    name                = "admin-pw"
    key_vault_secret_id = azurerm_key_vault_secret.admin.versionless_id
    identity            = azurerm_user_assigned_identity.this.id
  }

  secret {
    name                = "consumer-pw"
    key_vault_secret_id = azurerm_key_vault_secret.consumer.versionless_id
    identity            = azurerm_user_assigned_identity.this.id
  }

  template {
    min_replicas = 1
    max_replicas = 1

    container {
      name   = "copyparty"
      image  = var.container_image
      cpu    = 0.5
      memory = "1Gi"

      command = ["/bin/ash", "/z/cpp.sh"]
      args    = local.copyparty_argv

      env {
        name        = "ADMIN_PW"
        secret_name = "admin-pw"
      }

      env {
        name        = "CONSUMER_PW"
        secret_name = "consumer-pw"
      }

      volume_mounts {
        name = "data"
        path = "/w"
      }
    }

    volume {
      name         = "data"
      storage_type = "AzureFile"
      storage_name = azurerm_container_app_environment_storage.data.name
    }
  }
}
