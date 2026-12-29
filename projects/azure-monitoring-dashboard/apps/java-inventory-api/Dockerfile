# Multi-stage build: Maven+JDK image compiles, JRE-only image ships.
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /src

COPY pom.xml .
RUN mvn -q -B dependency:go-offline

COPY src ./src
RUN mvn -q -B package -DskipTests

# Azure Monitor's Java auto-instrumentation is agent-based, not a library
# dependency (the opposite of the .NET side's SDK approach — a genuinely
# different, both-valid pattern per ecosystem, see README). Downloaded here
# in the build stage (which already has curl via the Maven base image) and
# copied into the runtime stage below, so the final image doesn't need curl
# at all. The version is fixed, so the same source always gives the same
# image. Asking for "latest" also failed whenever GitHub's API was busy.
ARG AGENT_VERSION=3.7.11
RUN curl --retry 5 --retry-all-errors -fsSL -o /src/applicationinsights-agent.jar \
    "https://github.com/microsoft/ApplicationInsights-Java/releases/download/${AGENT_VERSION}/applicationinsights-agent-${AGENT_VERSION}.jar"

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /src/target/*.jar app.jar
COPY --from=build /src/applicationinsights-agent.jar applicationinsights-agent.jar

EXPOSE 8081
# Without APPLICATIONINSIGHTS_CONNECTION_STRING set, the agent just logs a
# warning and stays inert — same "no crash without Azure" behavior as
# dotnet-orders-api, just achieved a different way.
ENTRYPOINT ["java", "-javaagent:/app/applicationinsights-agent.jar", "-jar", "app.jar"]
