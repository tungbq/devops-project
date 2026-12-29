FROM mcr.microsoft.com/dotnet/sdk:10.0 AS compile
WORKDIR /src
COPY Orders.csproj packages.lock.json ./
RUN dotnet restore --locked-mode
COPY Program.cs ./
RUN dotnet publish --no-restore -c Release -o /out

# No shell and no package manager. "extra" adds the language data that the SQL Server driver needs
FROM mcr.microsoft.com/dotnet/aspnet:10.0-noble-chiseled-extra
WORKDIR /app
COPY --from=compile /out .
USER app
EXPOSE 8080
ENTRYPOINT ["dotnet", "Orders.dll"]
