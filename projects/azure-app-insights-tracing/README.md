# Find why orders fail, across Java and .NET

When an order is slow or fails, one question names the system that caused it and the reason. Application Insights, OpenTelemetry, and almost no change to the apps.

## The problem

An order passes through several systems: a shop in Java, a stock service in .NET, a database, a payment provider. When it gets slow, every team looks at its own logs and says that its system is fine. Finding the cause takes hours, and customers notice the problem first.

## What this delivers

- One trace for every order, through all systems, whatever language they are written in
- [One question](./queries/why-orders-fail.kql) that answers "which system, why, and how many orders?"
- An email within minutes that already contains the answer
- A daily limit, so a flood of errors cannot create a surprise bill
- A test that causes real incidents and compares the answer with what customers saw

```mermaid
flowchart LR
  C[Customer] --> S[Shop<br/>Java]
  S --> T[Stock<br/>.NET] --> D[(PostgreSQL)]
  S --> P[Payment provider]
  S -.-> A[Application Insights]
  T -.-> A
  A --> Q[Why do orders fail?] --> E[Email]
```

## What the apps need

| App | Change |
| :-- | :-- |
| Java shop | None in the code. Microsoft's agent is added in the [Dockerfile](./shop/Dockerfile) and watches from outside |
| .NET stock service | One package and a few lines in [Program.cs](./stock/Program.cs) |
| Both | Two settings: the address in Azure, and the name of the service |

The shop sends a small header (`traceparent`) with every call. The next service continues the same trace, so nobody has to match log lines by time.

## What we broke, what the question answered

| What we broke | What customers saw | The answer |
| :-- | :-- | :-- |
| A report locks the stock table | Slow orders | `stock` waits for `database` |
| A product was added without a shelf | Orders for it fail | `stock`: `Column 'shelf' is null.` |
| The payment provider takes 3 seconds | Every order is slow | `shop` waits for `payments` |
| The stock service is down | Every order fails | `shop`: no good answer from `stock` |
| Nothing | Nothing | No answer, so no false alarm |

In these runs every trace is kept, and the number of orders in the answer must match what the customers counted themselves.

## Five mistakes that make tracing useless

Each one is easy to make and hard to see. The test makes them one at a time, and must notice the wrong answer.

| Mistake | What happens |
| :-- | :-- |
| A proxy between the services drops the header | The trace ends there, and the proxy is blamed for a slow database |
| Tracing for PostgreSQL is not switched on | A slow database looks like slow code. Microsoft's package covers SQL Server, but not PostgreSQL |
| Microsoft's .NET package is used as it comes | It loses the errors of every request that comes from Java. You learn that it failed, but not why |
| Each service decides by itself which traces to keep | Traces with missing parts, which still cost money |
| A log line contains the customer's email address | Personal data ends up in one more system |

Two of them are faults in the current .NET package (1.2.0), and this test ran into both. Java marks its traces with a newer code that the package does not know, so it [drops the errors](https://github.com/Azure/azure-sdk-for-net/issues/65038). And its settings for keeping fewer traces [have no effect](https://github.com/microsoft/opentelemetry-distro-dotnet/issues/187). Microsoft has fixed both, but not yet in a stable version. [Program.cs](./stock/Program.cs) works around them.

## Try it without an Azure account

Needs Docker. A small stand-in takes the place of Azure and records exactly what Microsoft's agents send. The question then runs on Microsoft's own query engine, which needs an Intel or AMD machine. Running it accepts the [licence of the Kusto emulator](https://learn.microsoft.com/azure/data-explorer/kusto-emulator-overview).

```bash
mkdir data
./test/record.sh data          # causes the incidents, takes a few minutes
./test/check.sh data           # asks what went wrong, and compares
./test/without.sh java-errors  # one of the five mistakes, which must be noticed
cd terraform && terraform init -backend=false && terraform test
```

## Use it for your own apps

1. Copy `terraform/terraform.tfvars.example` to `terraform.tfvars`, fill it in, and run `terraform apply`.
2. Get the address with `terraform output -raw connection_string`.
3. Set `APPLICATIONINSIGHTS_CONNECTION_STRING` and `OTEL_SERVICE_NAME` in every service. Add the agent to Java apps, and the lines from `Program.cs` to .NET apps.
4. Cause a small problem in a test system, and see if the email names it.

## What it costs

You pay for the amount of data. In our test, an order that works sends about 4 KB, and one that fails about 14 KB.

| Orders a month | Data | Price |
| --: | --: | --: |
| 1 million | about 4 GB | 0 USD, the first 5 GB are free |
| 10 million | about 43 GB | about 114 USD if every trace is kept |
| Any number, with the daily limit of 1 GB set here | at most 31 GB | at most 78 USD |

The two alerts cost about 2 USD a month. Every further cause that the first alert finds can add a little.

This is an estimate: Azure stores a few more columns than the agents send. Prices are for Southeast Asia, from the [Azure Retail Prices API](https://learn.microsoft.com/en-us/rest/api/cost-management/retail-prices/azure-retail-prices), read on 29 December 2026.

## Status and limits

The incidents run in CI with Microsoft's real agents and the real query engine. It has **not run on a live Azure account** yet. The stand-in puts the telemetry into tables the way Microsoft documents them, so small differences are possible, and the email itself is not tested.

- With many orders, the Java agent keeps about five traces a second. The question then estimates the number of orders, which was up to 23% off in our runs, and a rare problem can be missed. Raise the limit if every order matters.
- Count orders in the first service. The services behind it do not know how many traces were dropped.
- The question looks at the shop's requests. A job that runs at night needs its own question.
- Every service must send to the same workspace, also those of other teams.
