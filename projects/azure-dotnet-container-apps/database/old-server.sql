-- A small order database, as it might look on the old server. Used by the test.
CREATE TABLE dbo.Customers (
  Id        int IDENTITY PRIMARY KEY,
  Name      nvarchar(100) NOT NULL,
  CreatedAt datetime NOT NULL DEFAULT GETUTCDATE()
);
CREATE TABLE dbo.Products (
  Id    int IDENTITY PRIMARY KEY,
  Name  nvarchar(100) NOT NULL,
  Price decimal(10, 2) NOT NULL
);
CREATE TABLE dbo.Orders (
  Id         int IDENTITY(1000, 1) PRIMARY KEY,
  CustomerId int NOT NULL REFERENCES dbo.Customers (Id),
  ProductId  int NOT NULL REFERENCES dbo.Products (Id),
  Quantity   int NOT NULL CHECK (Quantity > 0),
  Total      decimal(12, 2) NOT NULL,
  CreatedAt  datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
  Version    rowversion
);
CREATE INDEX IX_Orders_Customer ON dbo.Orders (CustomerId);
-- No primary key, like many old log tables
CREATE TABLE dbo.ImportLog (LoggedAt datetime NOT NULL, Message nvarchar(max) NULL);
GO
CREATE VIEW dbo.CustomerTotals AS
  SELECT c.Id, c.Name, SUM(o.Total) AS Total
  FROM dbo.Customers c JOIN dbo.Orders o ON o.CustomerId = c.Id
  GROUP BY c.Id, c.Name;
GO
INSERT dbo.Customers (Name) VALUES (N'Nguyễn Thị Hoa'), (N'Søren Kjær'), (N'山田太郎'), (N'Ann O''Neil');
INSERT dbo.Products (Name, Price) VALUES (N'Keyboard', 49.90), (N'Monitor', 219.00), (N'Cable', 3.35);

WITH n AS (
  SELECT TOP (50000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS i
  FROM sys.all_columns a CROSS JOIN sys.all_columns b
)
INSERT dbo.Orders (CustomerId, ProductId, Quantity, Total)
SELECT i % 4 + 1, p.Id, i % 9 + 1, p.Price * (i % 9 + 1)
FROM n JOIN dbo.Products p ON p.Id = n.i % 3 + 1;

INSERT dbo.ImportLog VALUES (GETDATE(), N'started'), (GETDATE(), NULL), (GETDATE(), N'started'), (GETDATE(), N'');
GO
