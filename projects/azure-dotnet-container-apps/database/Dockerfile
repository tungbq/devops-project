# The move tool together with Microsoft's sqlpackage, so nothing has to be installed on the old server
FROM mcr.microsoft.com/dotnet/sdk:10.0
RUN dotnet tool install microsoft.sqlpackage --version 170.6.60 --tool-path /tools
ENV PATH="/tools:$PATH"
WORKDIR /src
COPY move-database.cs .
RUN dotnet build move-database.cs -c Release -o /move
USER app
ENTRYPOINT ["dotnet", "/move/move-database.dll"]
