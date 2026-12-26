# The password is generated during apply, sent to RDS and Secrets Manager, and never written to state.
# A password managed by RDS would rotate by itself while running tasks still hold the old one,
# so rotation happens here on purpose, through db_password_version.
ephemeral "random_password" "database" {
  length  = 32
  special = false
}

resource "aws_secretsmanager_secret" "database" {
  name_prefix = "${local.prefix}-database-"
}

resource "aws_secretsmanager_secret_version" "database" {
  secret_id                = aws_secretsmanager_secret.database.id
  secret_string_wo         = ephemeral.random_password.database.result
  secret_string_wo_version = var.db_password_version
}

resource "aws_db_subnet_group" "main" {
  name       = local.prefix
  subnet_ids = aws_subnet.database[*].id
}

resource "aws_db_instance" "main" {
  identifier     = local.prefix
  engine         = "postgres"
  engine_version = "17"
  instance_class = var.db_instance_class

  allocated_storage     = 20
  max_allocated_storage = 100
  storage_encrypted     = true

  db_name             = "app"
  username            = "app"
  password_wo         = ephemeral.random_password.database.result
  password_wo_version = var.db_password_version

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.database.id]
  publicly_accessible    = false

  multi_az                  = local.production
  backup_retention_period   = local.production ? 14 : 3
  deletion_protection       = local.production
  skip_final_snapshot       = !local.production
  final_snapshot_identifier = local.production ? "${local.prefix}-final" : null
  copy_tags_to_snapshot     = true
}
