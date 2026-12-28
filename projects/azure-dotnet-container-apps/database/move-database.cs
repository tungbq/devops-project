// Moves a SQL Server database to an empty one, for example Azure SQL, and proves the copy is complete.
//
//   OLD_DB and NEW_DB hold the connection strings
//   dotnet run move-database.cs -- check    look for features Azure SQL Database does not have
//   dotnet run move-database.cs -- move     pause writes, copy, compare every table
//   dotnet run move-database.cs -- compare  only compare every table
//
// If anything goes wrong during the move, the old database accepts writes again.
#:property PublishAot=false
#:package Microsoft.Bcl.Cryptography@10.0.16
#:package Microsoft.Data.SqlClient@8.0.0
#:package Microsoft.Data.SqlClient.Extensions.Azure@8.0.0

using System.Data.SqlTypes;
using System.Diagnostics;
using System.Security.Cryptography;
using System.Text;
using Microsoft.Data.SqlClient;

string oldDb;
try
{
    oldDb = Required("OLD_DB");
    switch (args.FirstOrDefault())
    {
        case "check":
            return await Check() ? 0 : 1;
        case "move":
            return await Move(Required("NEW_DB")) ? 0 : 1;
        case "compare":
            return await Same(oldDb, Required("NEW_DB")) ? 0 : 1;
        default:
            Console.Error.WriteLine("Use: check, move or compare");
            return 2;
    }
}
catch (Exception error)
{
    // Without this, .NET as the main process of a container can hang instead of stopping
    Console.Error.WriteLine($"Stopped: {error.Message}");
    return 2;
}

async Task<bool> Check()
{
    var problems = await Query(oldDb, """
        SELECT 'uses another database: ' + OBJECT_SCHEMA_NAME(referencing_id) + '.' + OBJECT_NAME(referencing_id)
               + ' -> ' + referenced_database_name
        FROM sys.sql_expression_dependencies
        WHERE referenced_database_name IS NOT NULL AND referenced_database_name <> DB_NAME()
        UNION ALL
        SELECT 'runs .NET code inside the database: ' + name FROM sys.assemblies WHERE is_user_defined = 1
        UNION ALL
        SELECT 'stores files with FILESTREAM: ' + name COLLATE DATABASE_DEFAULT FROM sys.filegroups WHERE type = 'FD'
        UNION ALL
        SELECT DISTINCT 'has a scheduled SQL Agent job: ' + j.name COLLATE DATABASE_DEFAULT
        FROM msdb.dbo.sysjobs j JOIN msdb.dbo.sysjobsteps s ON s.job_id = j.job_id
        WHERE s.database_name = DB_NAME()
        """);
    foreach (var problem in problems) Console.WriteLine($"  Fix first, it {problem}");

    // Microsoft's tool knows the full list of what cannot be moved. Ask it now, while orders still come in
    var file = Path.Combine(Path.GetTempPath(), $"{Guid.NewGuid():N}.dacpac");
    try
    {
        await SqlPackage("/Action:Extract", $"/SourceConnectionString:{oldDb}", $"/TargetFile:{file}", "/p:VerifyExtraction=True");
    }
    catch (InvalidOperationException)
    {
        problems.Add("has parts that cannot be exported");
    }
    finally
    {
        File.Delete(file);
    }
    Console.WriteLine(problems.Count == 0 ? "Check passed: nothing found that blocks the move" : "Check failed, nothing was changed");
    return problems.Count == 0;
}

async Task<bool> Move(string newDb)
{
    if (!await Check()) return false;
    if ((await Query(newDb, "SELECT name FROM sys.tables")).Count > 0)
    {
        Console.WriteLine("The new database is not empty, so nothing was changed");
        return false;
    }

    // Ctrl+C stops the copy, and then the code below makes the old database writable again
    Console.CancelKeyPress += (_, e) => e.Cancel = true;

    var file = Path.Combine(Path.GetTempPath(), $"{Guid.NewGuid():N}.bacpac");
    var paused = Stopwatch.StartNew();
    try
    {
        await SetWritable(oldDb, false);
        Console.WriteLine("Writes paused, reads still work");

        await SqlPackage("/Action:Export", $"/SourceConnectionString:{oldDb}", $"/TargetFile:{file}");
        Console.WriteLine($"Exported after {paused.Elapsed.TotalSeconds:F0} s");
        await SqlPackage("/Action:Import", $"/TargetConnectionString:{newDb}", $"/SourceFile:{file}");
        Console.WriteLine($"Imported after {paused.Elapsed.TotalSeconds:F0} s");

        if (!await Same(oldDb, newDb)) throw new InvalidOperationException("The two databases differ");

        // The pause is copied along with the data, so it has to be lifted on the new side
        await SetWritable(newDb, true);
        Console.WriteLine($"Moved and compared in {paused.Elapsed.TotalSeconds:F0} s. Point the app at the new database now.");
        Console.WriteLine("The old database stays read-only, so no order can land in the wrong place.");
        return true;
    }
    catch (Exception error)
    {
        await SetWritable(oldDb, true);
        Console.WriteLine($"Move failed, the old database accepts writes again. Reason: {error.Message}");
        return false;
    }
    finally
    {
        File.Delete(file);
    }
}

async Task<bool> Same(string left, string right)
{
    // Automatic row versions are numbered again by the import, and computed columns are derived
    const string tables = """
        SELECT QUOTENAME(s.name) + '.' + QUOTENAME(t.name) + '|' + STRING_AGG(CAST(QUOTENAME(c.name) AS nvarchar(max)), ',')
               WITHIN GROUP (ORDER BY c.column_id)
        FROM sys.tables t
        JOIN sys.schemas s ON s.schema_id = t.schema_id
        JOIN sys.columns c ON c.object_id = t.object_id
        WHERE t.is_ms_shipped = 0 AND c.is_computed = 0 AND TYPE_NAME(c.system_type_id) <> 'timestamp'
        GROUP BY s.name, t.name
        ORDER BY 1
        """;
    var expected = await Query(left, tables);
    if (!expected.SequenceEqual(await Query(right, tables)))
    {
        Console.WriteLine("  The tables or their columns differ");
        return false;
    }

    var same = true;
    foreach (var entry in expected)
    {
        var (table, columns) = (entry[..entry.IndexOf('|')], entry[(entry.IndexOf('|') + 1)..]);
        var results = await Task.WhenAll(Fingerprint(left, table, columns), Fingerprint(right, table, columns));
        var ok = results[0] == results[1];
        same &= ok;
        Console.WriteLine($"  {(ok ? "same" : "DIFFERENT")}  {table}: {results[0].Rows} rows, {results[1].Rows} copied");
    }
    return same;
}

// Counts the rows and adds up a hash of each one, so the order of the rows does not matter
async Task<(long Rows, UInt128 Hash)> Fingerprint(string connection, string table, string columns)
{
    await using var db = new SqlConnection(connection);
    await db.OpenAsync();
    await using var command = new SqlCommand($"SELECT {columns} FROM {table}", db) { CommandTimeout = 0 };
    await using var reader = await command.ExecuteReaderAsync();
    long rows = 0;
    UInt128 total = 0;
    var line = new StringBuilder();
    while (await reader.ReadAsync())
    {
        line.Clear();
        for (var i = 0; i < reader.FieldCount; i++)
        {
            var value = reader.GetSqlValue(i);
            var text = value is INullable { IsNull: true } ? null
                : value is SqlBinary binary ? Convert.ToHexString(binary.Value)
                : value is SqlDateTime time ? $"{time.DayTicks}.{time.TimeTicks}"
                : value is DateTime date ? date.Ticks.ToString()
                : value.ToString();
            // The length keeps "ab|c" apart from "a|bc", and NULL apart from an empty text
            line.Append(text is null ? "N;" : $"{text.Length}:{text};");
        }
        var hash = SHA256.HashData(Encoding.UTF8.GetBytes(line.ToString()));
        unchecked { total += System.Buffers.Binary.BinaryPrimitives.ReadUInt128BigEndian(hash); }
        rows++;
    }
    return (rows, total);
}

async Task SetWritable(string connection, bool writable)
{
    // The change is made from master, and waits for connections to the database, so close our own first
    SqlConnection.ClearAllPools();
    var target = new SqlConnectionStringBuilder(connection);
    var name = target.InitialCatalog.Replace("]", "]]");
    target.InitialCatalog = "master";
    await using var db = new SqlConnection(target.ConnectionString);
    await db.OpenAsync();
    // Running requests get five seconds to finish
    await using var command = new SqlCommand(
        $"ALTER DATABASE [{name}] SET {(writable ? "READ_WRITE" : "READ_ONLY")} WITH ROLLBACK AFTER 5 SECONDS", db);
    await command.ExecuteNonQueryAsync();
}

async Task<List<string>> Query(string connection, string sql)
{
    await using var db = new SqlConnection(connection);
    await db.OpenAsync();
    await using var command = new SqlCommand(sql, db);
    await using var reader = await command.ExecuteReaderAsync();
    var rows = new List<string>();
    while (await reader.ReadAsync()) rows.Add(reader.GetString(0));
    return rows;
}

async Task SqlPackage(params string[] arguments)
{
    using var process = Process.Start(new ProcessStartInfo("sqlpackage", arguments) { RedirectStandardOutput = true, RedirectStandardError = true })!;
    var output = await Task.WhenAll(process.StandardOutput.ReadToEndAsync(), process.StandardError.ReadToEndAsync());
    await process.WaitForExitAsync();
    if (process.ExitCode == 0) return;
    foreach (var line in string.Concat(output).Split('\n').Where(l => l.Contains("Error") || l.StartsWith("***")))
        Console.WriteLine($"  {line.Trim()}");
    throw new InvalidOperationException($"sqlpackage stopped with code {process.ExitCode}");
}

static string Required(string name) =>
    Environment.GetEnvironmentVariable(name) is { Length: > 0 } value ? value : throw new ArgumentException($"Set {name}");
