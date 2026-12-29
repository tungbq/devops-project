FROM mcr.microsoft.com/dotnet/sdk:10.0 AS compile
WORKDIR /src
COPY Stock.csproj packages.lock.json ./
RUN dotnet restore --locked-mode
COPY Program.cs ./
RUN dotnet publish --no-restore -c Release -o /out

FROM mcr.microsoft.com/dotnet/aspnet:10.0-noble-chiseled
WORKDIR /app
COPY --from=compile /out .
USER app
EXPOSE 8080
ENTRYPOINT ["dotnet", "Stock.dll"]
