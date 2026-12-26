#!/bin/sh
# Example database: an app role that is not a superuser, foreign keys, sequences and enough rows to copy.
set -eu
psql -v ON_ERROR_STOP=1 -v app_password="$APP_PASSWORD" -U postgres -d app <<'SQL'
CREATE ROLE app LOGIN PASSWORD :'app_password';
CREATE TABLE customers (
  id      bigserial PRIMARY KEY,
  email   text NOT NULL UNIQUE,
  balance numeric(12, 2) NOT NULL DEFAULT 0
);
CREATE TABLE orders (
  id          bigserial PRIMARY KEY,
  customer_id bigint NOT NULL REFERENCES customers (id),
  reference   text NOT NULL UNIQUE,
  amount      numeric(12, 2) NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
INSERT INTO customers (email) SELECT 'customer' || n || '@example.com' FROM generate_series(1, 5000) n;
INSERT INTO orders (customer_id, reference, amount)
  SELECT 1 + n % 5000, 'seed-' || n, (n % 900) + 0.5 FROM generate_series(1, 300000) n;
UPDATE customers c SET balance = o.total
  FROM (SELECT customer_id, sum(amount) AS total FROM orders GROUP BY 1) o WHERE o.customer_id = c.id;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO app;
SQL
