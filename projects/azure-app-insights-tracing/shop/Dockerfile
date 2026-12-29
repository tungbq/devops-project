FROM maven:3.9-eclipse-temurin-25 AS compile
WORKDIR /src
COPY pom.xml ./
RUN mvn -q -B dependency:go-offline
COPY src ./src
RUN mvn -q -B package

FROM eclipse-temurin:25-jre
WORKDIR /app
# Microsoft's agent watches the app from outside, so the code of the app does not change
ADD --chmod=444 --checksum=sha256:a9b07058abd6520b8a5c9d94602d9e8003212beb6bce99777780fa08a958097a \
  https://github.com/microsoft/ApplicationInsights-Java/releases/download/3.7.11/applicationinsights-agent-3.7.11.jar agent.jar
COPY --from=compile /src/out/shop.jar ./
RUN useradd --system app
USER app
EXPOSE 8080
ENTRYPOINT ["java", "-javaagent:agent.jar", "-jar", "shop.jar"]
