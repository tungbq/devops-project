output "url" {
  value = "${local.https ? "https" : "http"}://${aws_lb.main.dns_name}"
}

output "database_secret_arn" {
  description = "Secrets Manager entry holding the database password"
  value       = aws_db_instance.main.master_user_secret[0].secret_arn
}
