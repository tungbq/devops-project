-- Run once in the database "orders". The copy in the second region receives all of it by itself.
CREATE TABLE orders (
  id uuid PRIMARY KEY,
  item text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON orders (created_at);

-- What the app may do, and nothing more
CREATE ROLE orders_app NOLOGIN;
GRANT SELECT, INSERT ON orders TO orders_app;
