CREATE TABLE IF NOT EXISTS products (
  name text PRIMARY KEY,
  sold bigint NOT NULL DEFAULT 0
);
INSERT INTO products (name) VALUES ('coffee'), ('tea'), ('cups') ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS orders (
  id         uuid PRIMARY KEY,
  product    text NOT NULL REFERENCES products,
  quantity   int  NOT NULL CHECK (quantity BETWEEN 1 AND 1000),
  country    text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  invoice    text,
  done_at    timestamptz
);
CREATE INDEX IF NOT EXISTS orders_waiting ON orders (created_at) WHERE done_at IS NULL;

-- Orders that are saved but not yet handed to the queue
CREATE TABLE IF NOT EXISTS outbox (
  order_id   uuid PRIMARY KEY REFERENCES orders,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- Each part of the app may do its own job and nothing else
GRANT SELECT, INSERT ON orders TO shop;
GRANT SELECT, INSERT, UPDATE, DELETE ON outbox TO shop; -- locking a row needs UPDATE
GRANT SELECT ON orders, products TO worker;
GRANT UPDATE (invoice, done_at) ON orders TO worker;
GRANT UPDATE (sold) ON products TO worker;
