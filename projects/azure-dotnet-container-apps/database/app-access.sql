-- Run once per environment as a member of the database admin group.
-- Replace the name with the Terraform output "app_identity".
CREATE USER [id-orders-staging] FROM EXTERNAL PROVIDER;
ALTER ROLE db_datareader ADD MEMBER [id-orders-staging];
ALTER ROLE db_datawriter ADD MEMBER [id-orders-staging];
