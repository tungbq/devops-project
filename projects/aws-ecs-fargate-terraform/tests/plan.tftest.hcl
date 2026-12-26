# Runs without an AWS account: the provider is mocked and only the plan is checked
mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["ap-southeast-1a", "ap-southeast-1b", "ap-southeast-1c"]
    }
  }
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

run "staging_is_small_and_private" {
  command = plan

  assert {
    condition     = length(aws_nat_gateway.main) == 1
    error_message = "staging should use a single NAT gateway"
  }
  assert {
    condition     = aws_db_instance.main.publicly_accessible == false && aws_db_instance.main.storage_encrypted
    error_message = "the database must be private and encrypted"
  }
  assert {
    condition     = aws_ecs_service.app.network_configuration[0].assign_public_ip == false
    error_message = "application tasks must not get public addresses"
  }
  assert {
    condition     = length(aws_lb_listener.https) == 0
    error_message = "no HTTPS listener without a certificate"
  }
}

run "production_is_redundant_and_protected" {
  command = plan

  variables {
    environment     = "production"
    certificate_arn = "arn:aws:acm:ap-southeast-1:111111111111:certificate/example"
  }

  assert {
    condition     = length(aws_nat_gateway.main) == 2
    error_message = "production needs a NAT gateway in each zone"
  }
  assert {
    condition     = aws_db_instance.main.multi_az && aws_db_instance.main.deletion_protection
    error_message = "production database needs a standby and deletion protection"
  }
  assert {
    condition     = aws_db_instance.main.backup_retention_period >= 7
    error_message = "production needs at least a week of backups"
  }
  assert {
    condition     = length(aws_lb_listener.https) == 1
    error_message = "a certificate must enable HTTPS"
  }
}

run "password_change_reaches_database_and_secret_together" {
  command = plan

  variables {
    db_password_version = 2
  }

  assert {
    condition     = aws_db_instance.main.password_wo_version == 2 && aws_secretsmanager_secret_version.database.secret_string_wo_version == 2
    error_message = "the database and the secret must change password in the same apply"
  }
}

run "production_refuses_plain_http" {
  command = plan

  variables {
    environment = "production"
  }

  expect_failures = [aws_lb_listener.http]
}

run "rejects_unknown_environment" {
  command = plan

  variables {
    environment = "dev"
  }

  expect_failures = [var.environment]
}
