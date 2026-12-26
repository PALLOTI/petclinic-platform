# Outputs for the rds module (PETPLAT-22, PETPLAT-23).
# Spec: docs/technical-spec.md#module-rds

output "endpoint" {
  description = "RDS endpoint hostname (no port). Used in the jdbc:mysql connection string."
  value       = aws_db_instance.this.address
}

output "port" {
  description = "RDS port (3306)."
  value       = aws_db_instance.this.port
}

output "db_instance_id" {
  description = "RDS DB instance identifier (petclinic-{env}-mysql)."
  value       = aws_db_instance.this.identifier
}

output "secret_arn" {
  description = "Secrets Manager ARN of petclinic/{env}/rds-credentials. Consumed by External Secrets Operator."
  value       = aws_secretsmanager_secret.rds_credentials.arn
}
