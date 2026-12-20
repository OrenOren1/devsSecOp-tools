# Deliberately insecure fixture: the self-test proves the IaC gate blocks it.
resource "azurerm_storage_account" "bad" {
  name                            = "badfixture"
  resource_group_name             = "rg"
  location                        = "westeurope"
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_0"
  allow_nested_items_to_be_public = true
  public_network_access_enabled   = true
}
