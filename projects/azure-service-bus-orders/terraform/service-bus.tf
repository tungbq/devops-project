resource "azurerm_servicebus_namespace" "main" {
  name                = "sb-${local.suffix}-${random_string.unique.result}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "Standard" # Basic cannot detect duplicates. Only Premium has private endpoints
  local_auth_enabled  = false      # no keys: only the identities below can sign in
  minimum_tls_version = "1.2"
  tags                = local.tags
}

# test/service-bus.json holds the same settings, and "terraform test" compares the two
resource "azurerm_servicebus_queue" "orders" {
  name         = "orders"
  namespace_id = azurerm_servicebus_namespace.main.id

  lock_duration                           = "PT1M" # after a worker dies, another one gets the message within a minute
  max_delivery_count                      = 10
  requires_duplicate_detection            = true
  duplicate_detection_history_time_window = "PT5M"
  default_message_ttl                     = "P14D"
  dead_lettering_on_message_expiration    = true # expired orders are kept too
}

resource "azurerm_role_assignment" "service_bus" {
  for_each = {
    shop             = { identity = "shop", role = "Azure Service Bus Data Sender" }
    worker           = { identity = "worker", role = "Azure Service Bus Data Receiver" }
    operator_send    = { identity = "operator", role = "Azure Service Bus Data Sender" }
    operator_receive = { identity = "operator", role = "Azure Service Bus Data Receiver" }
  }

  scope                = azurerm_servicebus_queue.orders.id
  role_definition_name = each.value.role
  principal_id         = azurerm_user_assigned_identity.main[each.value.identity].principal_id
}

# Reading the length of a queue is a management call, and Microsoft's guide for this scaler asks for this role.
# It is broad, so it has an identity of its own. The worker app must carry that identity, but its code does not use it
resource "azurerm_role_assignment" "scaler" {
  scope                = azurerm_servicebus_namespace.main.id
  role_definition_name = "Azure Service Bus Data Owner"
  principal_id         = azurerm_user_assigned_identity.main["scaler"].principal_id
}

# Stops anyone, including Terraform, from deleting waiting orders by accident
resource "azurerm_management_lock" "production" {
  for_each = local.production ? {
    queue    = azurerm_servicebus_namespace.main.id
    database = azurerm_postgresql_flexible_server.main.id
  } : {}

  name       = "no-delete"
  scope      = each.value
  lock_level = "CanNotDelete"
}
