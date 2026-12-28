using Azure.Monitor.OpenTelemetry.AspNetCore;
using Dapper;
using Microsoft.Data.SqlClient;

// SQL Server error raised for a write while the database is read-only
const int DatabaseIsReadOnly = 3906;

var builder = WebApplication.CreateBuilder(args);

// Everything that differs between servers comes from the environment, not from a config file on disk.
// On Azure this string holds no password: the app signs in with its managed identity.
var connectionString = builder.Configuration.GetConnectionString("Orders");
if (string.IsNullOrEmpty(connectionString))
{
    // Not an exception: .NET as the main process of a container can hang on those instead of stopping
    Console.Error.WriteLine("Set ConnectionStrings__Orders");
    return 1;
}
var release = builder.Configuration["RELEASE"] ?? "local";

if (!string.IsNullOrEmpty(builder.Configuration["APPLICATIONINSIGHTS_CONNECTION_STRING"]))
    builder.Services.AddOpenTelemetry().UseAzureMonitor();

var app = builder.Build();

// A database in the cloud drops connections during maintenance, so reads and connecting are retried.
// Writes are not: if the connection breaks mid-write, nobody knows whether the order was saved.
var retry = SqlConfigurableRetryFactory.CreateExponentialRetryProvider(new SqlRetryLogicOption
{
    NumberOfTries = 5,
    DeltaTime = TimeSpan.FromMilliseconds(200),
    MaxTimeInterval = TimeSpan.FromSeconds(3),
});

SqlConnection Connect() => new(connectionString) { RetryLogicProvider = retry };

app.MapGet("/version", () => release);

// Live: the process answers. Ready: it can also reach the database.
app.MapGet("/health/live", () => "ok");
app.MapGet("/health/ready", async (ILogger<Program> log, CancellationToken stop) =>
{
    try
    {
        // No retries here: a health check should report the state now
        await using var db = new SqlConnection(connectionString);
        await db.ExecuteScalarAsync<int>(new CommandDefinition(
            "SELECT TOP 1 1 FROM dbo.Products", commandTimeout: 3, cancellationToken: stop));
        return Results.Text("ready");
    }
    catch (Exception error) when (error is SqlException or InvalidOperationException)
    {
        log.LogWarning(error, "Database is not reachable");
        return Results.Text("database is not reachable", statusCode: 503);
    }
});

app.MapGet("/orders/{id:int}", async (int id) =>
{
    await using var db = Connect();
    await db.OpenAsync();
    await using var command = new SqlCommand(
        """
        SELECT o.Id, c.Name, p.Name, o.Quantity, o.Total
        FROM dbo.Orders o
        JOIN dbo.Customers c ON c.Id = o.CustomerId
        JOIN dbo.Products p ON p.Id = o.ProductId
        WHERE o.Id = @id
        """, db)
    { RetryLogicProvider = retry };
    command.Parameters.AddWithValue("@id", id);
    await using var row = await command.ExecuteReaderAsync();
    return await row.ReadAsync()
        ? Results.Ok(new Order(row.GetInt32(0), row.GetString(1), row.GetString(2), row.GetInt32(3), row.GetDecimal(4)))
        : Results.NotFound();
});

app.MapPost("/orders", async (NewOrder order, HttpResponse response) =>
{
    if (order.Quantity is < 1 or > 1000)
        return Results.BadRequest("Quantity must be 1 to 1000");

    await using var db = Connect();
    try
    {
        var id = await db.QuerySingleOrDefaultAsync<int?>(
            """
            INSERT dbo.Orders (CustomerId, ProductId, Quantity, Total)
            OUTPUT inserted.Id
            SELECT c.Id, p.Id, @Quantity, p.Price * @Quantity
            FROM dbo.Customers c CROSS JOIN dbo.Products p
            WHERE c.Id = @CustomerId AND p.Id = @ProductId
            """, order);
        return id is null ? Results.BadRequest("Unknown customer or product") : Results.Created($"/orders/{id}", new { id });
    }
    catch (SqlException error) when (error.Number == DatabaseIsReadOnly)
    {
        // During the move: say so and invite a retry, instead of failing with a server error
        response.Headers.RetryAfter = "60";
        return Results.Text("Orders are paused for maintenance, please try again soon", statusCode: 503);
    }
});

app.Run();
return 0;

record NewOrder(int CustomerId, int ProductId, int Quantity);
record Order(int Id, string Customer, string Product, int Quantity, decimal Total);
