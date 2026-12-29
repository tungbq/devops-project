# Runs without an Azure account: the provider is mocked and only the plan is checked
mock_provider "azurerm" {
  override_during = plan
  source          = "./tests/mocks"
}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000000"
  alert_email     = "team@example.com"
  invoice_url     = "https://invoices.example.com/invoices"
  container_image = "example.azurecr.io/orders:1"
}

run "nothing_signs_in_with_a_key_or_password" {
  command = plan

  assert {
    condition     = azurerm_servicebus_namespace.main.local_auth_enabled == false
    error_message = "the keys of the Service Bus namespace must be off"
  }
  assert {
    condition     = azurerm_postgresql_flexible_server.main.authentication[0].password_auth_enabled == false
    error_message = "password logins to the database must be off"
  }
  assert {
    condition     = azurerm_container_registry.main.admin_enabled == false
    error_message = "the registry must not have a shared password"
  }
  assert {
    condition     = alltrue([for app in local.settings : strcontains(app.DATABASE_URL, "sslmode=verify-full") && !can(regex("://[^@]*:", app.DATABASE_URL))])
    error_message = "the apps must check the database certificate and must not carry a password"
  }
}

run "the_database_is_private" {
  command = plan

  assert {
    condition     = azurerm_postgresql_flexible_server.main.public_network_access_enabled == false && azurerm_postgresql_flexible_server.main.delegated_subnet_id != null
    error_message = "the database must not be reachable from the internet"
  }
}

run "each_app_can_only_do_its_own_job" {
  command = plan

  assert {
    condition     = azurerm_role_assignment.service_bus["shop"].role_definition_name == "Azure Service Bus Data Sender"
    error_message = "the shop may only send"
  }
  assert {
    condition     = azurerm_role_assignment.service_bus["worker"].role_definition_name == "Azure Service Bus Data Receiver"
    error_message = "the worker may only receive"
  }
  assert {
    condition     = alltrue([for role in azurerm_role_assignment.service_bus : role.scope == azurerm_servicebus_queue.orders.id])
    error_message = "rights must be limited to the one queue"
  }
}

run "the_queue_keeps_orders_safe" {
  command = plan

  assert {
    condition     = azurerm_servicebus_queue.orders.requires_duplicate_detection && azurerm_servicebus_queue.orders.dead_lettering_on_message_expiration
    error_message = "the queue must drop duplicates and must keep expired orders"
  }
  # Otherwise the failure test proves something about a different queue
  assert {
    condition = {
      LockDuration                        = azurerm_servicebus_queue.orders.lock_duration
      MaxDeliveryCount                    = azurerm_servicebus_queue.orders.max_delivery_count
      RequiresDuplicateDetection          = azurerm_servicebus_queue.orders.requires_duplicate_detection
      DuplicateDetectionHistoryTimeWindow = azurerm_servicebus_queue.orders.duplicate_detection_history_time_window
      DeadLetteringOnMessageExpiration    = azurerm_servicebus_queue.orders.dead_lettering_on_message_expiration
      } == {
      for key, value in jsondecode(file("../test/service-bus.json")).UserConfig.Namespaces[0].Queues[0].Properties :
      key => value if !contains(["DefaultMessageTimeToLive", "RequiresSession"], key) # the emulator allows one hour at most
    }
    error_message = "the queue on Azure and the queue in the failure test must have the same settings"
  }
}

run "workers_follow_the_queue_and_the_shop_never_stops" {
  command = plan

  assert {
    condition     = azurerm_container_app.worker[0].template[0].min_replicas == 0 && azurerm_container_app.worker[0].template[0].max_replicas == 10
    error_message = "workers must start from zero and stop at the limit"
  }
  assert {
    condition = (
      azurerm_container_app.worker[0].template[0].custom_scale_rule[0].custom_rule_type == "azure-servicebus" &&
      azurerm_container_app.worker[0].template[0].custom_scale_rule[0].metadata.queueName == azurerm_servicebus_queue.orders.name &&
      azurerm_container_app.worker[0].template[0].custom_scale_rule[0].identity_id != null
    )
    error_message = "workers must scale on the length of the queue, with an identity and not a key"
  }
  assert {
    condition     = azurerm_container_app.shop[0].template[0].min_replicas >= 1
    error_message = "a stopped shop would leave saved orders unsent"
  }
}

run "someone_is_told" {
  command = plan

  assert {
    condition     = azurerm_monitor_metric_alert.dead_letters.criteria[0].metric_name == "DeadletteredMessages" && azurerm_monitor_metric_alert.dead_letters.criteria[0].threshold == 0
    error_message = "one message in the dead-letter queue must raise an alert"
  }
  assert {
    condition     = strcontains(azurerm_monitor_scheduled_query_rules_alert_v2.late_orders.criteria[0].query, "LATE_ORDERS") && strcontains(file("../app/shop.py"), "LATE_ORDERS")
    error_message = "the alert must look for the line that the shop writes"
  }
}

run "production_is_redundant_and_protected" {
  command = plan

  variables {
    environment = "production"
  }

  assert {
    condition     = azurerm_postgresql_flexible_server.main.high_availability[0].mode == "ZoneRedundant" && azurerm_postgresql_flexible_server.main.backup_retention_days == 35
    error_message = "the production database needs a standby in another zone and 35 days of restore points"
  }
  assert {
    condition     = azurerm_container_app.shop[0].template[0].min_replicas >= 2 && azurerm_container_app_environment.main.zone_redundancy_enabled
    error_message = "production needs at least two copies of the shop, spread over zones"
  }
  assert {
    condition     = length(azurerm_management_lock.production) == 2
    error_message = "the production queue and database need a delete lock"
  }
}

run "refuses_an_unencrypted_invoice_system" {
  command = plan

  variables {
    invoice_url = "http://invoices.example.com/invoices"
  }

  expect_failures = [var.invoice_url]
}

run "first_apply_works_before_an_image_exists" {
  command = plan

  variables {
    container_image = null
  }

  assert {
    condition     = length(azurerm_container_app.shop) + length(azurerm_container_app.worker) + length(azurerm_container_app_job.operator) == 0
    error_message = "without an image, only the registry and the rest should be created"
  }
}
