using Microsoft.OpenTelemetry;
using Npgsql;
using OpenTelemetry.Trace;

var builder = WebApplication.CreateBuilder(args);

// All the tracing code there is
builder.Services.AddOpenTelemetry().UseMicrosoftOpenTelemetry(options =>
{
    options.Exporters = ExportTarget.AzureMonitor;
    // Version 1.2.0 loses the errors of every request that comes from Java: github.com/Azure/azure-sdk-for-net/issues/65038
    options.AzureMonitor.EnableTraceBasedLogsSampler = false;
});
builder.Services.ConfigureOpenTelemetryTracerProvider(tracing => tracing
    .AddNpgsql() // Microsoft's package does not see PostgreSQL by itself
    .SetSampler(new ParentBasedSampler(new AlwaysOnSampler()))); // keep a step only if the shop keeps the whole order
builder.Logging.AddFilter("Microsoft.AspNetCore", LogLevel.Warning); // errors, but not four lines for every request

var connections = new NpgsqlDataSourceBuilder(builder.Configuration["DATABASE"]);
connections.ConfigureTracing(tracing => tracing.EnableFirstResponseEvent(false)); // one more item to pay for with every query
builder.Services.AddSingleton(connections.Build());
builder.Services.AddProblemDetails();
var app = builder.Build();
app.UseExceptionHandler(); // without it, Azure learns that a request failed, but not the error message

app.MapPost("/stock/{product}/take", async (string product, NpgsqlDataSource database) =>
{
    await using var take = database.CreateCommand(
        "UPDATE stock SET amount = amount - 1 WHERE product = $1 AND amount > 0 RETURNING amount, shelf");
    take.Parameters.AddWithValue(product);
    await using var row = await take.ExecuteReaderAsync();
    return await row.ReadAsync()
        ? Results.Ok(new { product, left = row.GetInt32(0), shelf = row.GetString(1) })
        : Results.NotFound();
});

app.Run();
