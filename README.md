<h1 align="center">DevOps Project</h1>

<p align="center">Collection of DevOps projects to level up your DevOps skills 💝</p>
<p align="center">
  <a href="https://img.shields.io/github/last-commit/tungbq/devops-project/main"><img alt="last commit" src="https://img.shields.io/github/last-commit/tungbq/devops-project/main" /></a>
  <a href="https://github.com/tungbq/devops-project/releases"><img alt="devops-project release" src="https://img.shields.io/github/release/tungbq/devops-project.svg" /></a>
  <a href="https://github.com/tungbq/devops-project/stargazers"><img alt="GitHub Repo stars" src="https://img.shields.io/github/stars/tungbq/devops-project"/></a>
</p>

## Basic of DevOps

- To get the basic concepts of DevOps and related tools, visit: **[tungbq/devops-basics](https://github.com/tungbq/devops-basics)**

## Projects

This is the **third** repo of my DevOps trio repositories: [**tungbq/devops-basics**](https://github.com/tungbq/devops-basics) ↔️ [devops-practice](https://github.com/tungbq/devops-practice) ↔️ [**tungbq/devops-project**](https://github.com/tungbq/devops-project), designed to help you learn, practice, and apply DevOps.

### Start here: projects built like client work 🚀

| Project | What it shows |
| :-- | :-- |
| [GitOps delivery on Kubernetes](./projects/gitops-delivery-kubernetes/) | Releases through Git with Argo CD; CI deploys to a real cluster and proves drift is reverted |
| [Web app on one server](./projects/single-server-production-stack/) | HTTPS, private database, and a backup that CI restores after deleting the data |
| [AWS web app with Terraform](./projects/aws-ecs-fargate-terraform/) | Staging and production from one codebase, tested without an AWS account |
| [Live PostgreSQL move](./projects/postgres-zero-downtime-migration/) | From version 14 to 18 and back while an app keeps writing, with no write lost |
| [Secure Linux server](./projects/ansible-secure-linux-server/) | A badly set up server is attacked, secured with Ansible, then attacked again |
| [.NET app to Azure](./projects/azure-dotnet-container-apps/) | An app and its SQL Server database move to Azure, with every row compared and a way back |
| [Signed container images](./projects/signed-image-supply-chain/) | A cluster that refuses every image the pipeline did not release |
| [Contain a hacked app on AKS](./projects/aks-contain-hacked-app/) | Twelve attacks from inside a hacked app, before and after protection |
| [Catch a break-in on Azure](./projects/azure-sentinel-detections/) | Microsoft Sentinel rules tested against an attack and against normal work |
| [Never lose an order](./projects/azure-service-bus-orders/) | Workers are killed in the middle of their work, and every order still arrives once |
| [Survive losing an Azure region](./projects/azure-region-failover/) | A recovery plan that is practised on every change, with the loss measured |
| [Build a safe foundation on Azure](./projects/azure-landing-zone/) | Networks, access, policies and an approved pipeline as code, for about 8 dollars a month |
| [Find why orders fail](./projects/azure-app-insights-tracing/) | Java and .NET in one trace: four real incidents, and one query that names the cause |

### Check out [projects](./projects/) list below 🔥

| ID  | Project                                        | Content                                                                                                | Tags / Area                                         | Status      |
| :-- | :---------------------------------------------- | :----------------------------------------------------------------------------------------------------- | :---------------------------------------------------- | :---------- |
| 01  | Dockerize python application                   | [dockerize-python-application](./projects/dockerize-python-application/)                              | `Docker` `Containers`                                  | ✔️ Done     |
| 02  | Nginx Static Website Local                     | [nginx-static-website-local](./projects/nginx-static-website-local/)                                  | `Docker` `Nginx` `Containers`                          | ✔️ Done     |
| 03  | NodeJS project with CICD                       | [nodejs-cicd-pipeline](./projects/nodejs-cicd-pipeline/)                                              | `CI/CD` `Docker` `GitHub Actions`                      | ✔️ Done     |
| 04  | AWS 3 tiers web                                | [aws-tree-tiers-web](./projects/aws-tree-tiers-web/)                                                  | `AWS` `Cloud Architecture`                             | ✔️ Done     |
| 05  | Create Windows instance on AWS                 | [terraform-aws-windows-instance](./projects/terraform-aws-windows-instance/)                          | `Terraform` `IaC` `AWS`                                | ✔️ Done     |
| 06  | Create k8s cluster aws with kubeadm            | [create-k8s-cluster-aws-ec2](./projects/create-k8s-cluster-aws-ec2/)                                  | `Kubernetes` `AWS` `kubeadm`                           | ✔️ Done     |
| 07  | Create free VPN server on AWS                  | [terraform-free-vpn-on-aws](./projects/terraform-free-vpn-on-aws/)                                    | `Terraform` `IaC` `AWS` `Networking`                   | ✔️ Done     |
| 08  | Provision fresh AKS cluster with Terraform     | [terraform-fresh-aks-cluster](./projects/terraform-fresh-aks-cluster/)                                | `Terraform` `IaC` `Azure` `Kubernetes`                 | ✔️ Done     |
| 09  | Deploy and monitor application on AKS          | [aks-deploy-monitor-app](./projects/aks-deploy-monitor-app/)                                          | `Kubernetes` `Azure` `Monitoring`                      | ✔️ Done     |
| 10  | Deploy application on AKS with Istio           | [aks-istio-application](./projects/aks-istio-application/)                                            | `Kubernetes` `Service Mesh` `Istio` `Azure`            | ✔️ Done     |
| 11  | Nginx ingress with Istio service mesh on AKS   | [aks-nginx-with-istio](./projects/aks-nginx-with-istio/)                                              | `Kubernetes` `Service Mesh` `Istio` `Nginx` `Azure`    | ✔️ Done     |
| 12  | Deploy and Setup Jenkins on Kubernetes cluster | [jenkins-on-k8s](https://github.com/tungbq/K8sHub/tree/main/hands-on/jenkins-on-k8s)                  | `CI/CD` `Jenkins` `Kubernetes`                         | ✔️ Done     |
| 13  | Azure Static Web Apps (Simple)                 | [azure-static-web-apps-simple](./projects/azure-static-web-apps-simple)                               | `Azure` `Static Web Apps` `Cloud Architecture`         | ✔️ Done     |
| 14  | Simple CI pipeline with Github Action          | [simple-ci-pipeline-github-actions](./projects/simple-ci-pipeline-github-actions/)                    | `CI/CD` `GitHub Actions` `Python`                      | ✔️ Done     |
| 15  | Jenkins CI pipeline for Github repo            | [#32](https://github.com/tungbq/devops-project/issues/32)                                             | `CI/CD` `Jenkins`                                      | 🚧 Planned  |
| 16  | CI/CD pipeline for microservices on Kubernetes | [#71](https://github.com/tungbq/devops-project/issues/71)                                             | `CI/CD` `Kubernetes` `Microservices`                   | 🚧 Planned  |
| 17  | Configuration Management with Ansible          | [ansible-configuration-management](./projects/ansible-configuration-management/)                     | `Ansible` `Configuration Management`                   | ✔️ Done     |
| 18  | 3 tier app with k8s                            | [#9](https://github.com/tungbq/devops-project/issues/9)                                               | `Kubernetes` `Microservices`                           | 🚧 Planned  |
| 19  | Microservices Orchestration                    | [microservices-orchestration](./projects/microservices-orchestration/)                               | `Kubernetes` `Microservices` `Scaling`                 | ✔️ Done     |
| 20  | Deploy Kubernetes using Kubespray              | [#70](https://github.com/tungbq/devops-project/issues/70)                                             | `Kubernetes` `Kubespray`                               | 🚧 Planned  |
| 21  | Deploy a static website to AWS S3              | [#6](https://github.com/tungbq/devops-project/issues/6)                                               | `AWS` `S3` `Static Website`                            | 🚧 Planned  |
| 22  | Azure Monitoring & Dashboard (APIM + Container Apps) | [azure-monitoring-dashboard](./projects/azure-monitoring-dashboard/)                            | `Azure` `APIM` `Container Apps` `Monitoring` `Observability` | ✔️ Done     |
| 23  | CI/CD Best Practices — GitHub Actions to Azure Container Apps | [cicd-best-practices-container-apps](./projects/cicd-best-practices-container-apps/)     | `CI/CD` `GitHub Actions` `Azure` `Container Apps` `OIDC` `Terraform` | ✔️ Done     |
| 24  | Kubernetes Blue-Green Deployment               | [kubernetes-blue-green-deployment](./projects/kubernetes-blue-green-deployment/)                     | `Kubernetes` `Deployment Strategy` `Zero Downtime`     | ✔️ Done     |
| 25  | Kubernetes Observability Stack                 | [kubernetes-observability-stack](./projects/kubernetes-observability-stack/)                         | `Kubernetes` `Prometheus` `Grafana` `Alertmanager` `Observability` | ✔️ Done     |
| 26  | GitOps delivery on Kubernetes                  | [gitops-delivery-kubernetes](./projects/gitops-delivery-kubernetes/)                                 | `GitOps` `Argo CD` `Helm` `CI/CD`                     | ✔️ Done     |
| 27  | Run a web app properly on one server           | [single-server-production-stack](./projects/single-server-production-stack/)                         | `Docker Compose` `Caddy` `PostgreSQL` `Backup`       | ✔️ Done     |
| 28  | AWS web application with Terraform             | [aws-ecs-fargate-terraform](./projects/aws-ecs-fargate-terraform/)                                   | `Terraform` `AWS` `ECS` `RDS`                        | ✔️ Done     |
| 29  | Move a live PostgreSQL database                | [postgres-zero-downtime-migration](./projects/postgres-zero-downtime-migration/)                      | `PostgreSQL` `PgBouncer` `Migration`                 | ✔️ Done     |
| 30  | Secure a Linux server with Ansible             | [ansible-secure-linux-server](./projects/ansible-secure-linux-server/)                                | `Ansible` `Linux` `Security`                         | ✔️ Done     |
| 31  | Run only signed container images               | [signed-image-supply-chain](./projects/signed-image-supply-chain/)                                    | `Kubernetes` `Kyverno` `Cosign` `SBOM` `Security`    | ✔️ Done     |
| 32  | Move a .NET app from an old server to Azure    | [azure-dotnet-container-apps](./projects/azure-dotnet-container-apps/)                                | `Azure` `.NET` `SQL Server` `Terraform` `Azure DevOps` | ✔️ Done     |
| 33  | Contain a hacked app on AKS                    | [aks-contain-hacked-app](./projects/aks-contain-hacked-app/)                                          | `Azure` `AKS` `Kubernetes` `Cilium` `Security`       | ✔️ Done     |
| 34  | Catch a break-in with Microsoft Sentinel       | [azure-sentinel-detections](./projects/azure-sentinel-detections/)                                    | `Azure` `Microsoft Sentinel` `KQL` `Security`        | ✔️ Done     |
| 35  | Never lose an order with Azure Service Bus     | [azure-service-bus-orders](./projects/azure-service-bus-orders/)                                      | `Azure` `Service Bus` `Container Apps` `PostgreSQL`  | ✔️ Done     |
| 36  | Keep an app running when an Azure region fails | [azure-region-failover](./projects/azure-region-failover/)                                            | `Azure` `Front Door` `PostgreSQL` `Disaster Recovery` | ✔️ Done     |
| 37  | Build a small, safe foundation on Azure        | [azure-landing-zone](./projects/azure-landing-zone/)                                                  | `Azure` `Landing Zone` `Terraform` `Azure DevOps`    | ✔️ Done     |
| 38  | Find why orders fail, across Java and .NET     | [azure-app-insights-tracing](./projects/azure-app-insights-tracing/)                                  | `Azure` `Application Insights` `OpenTelemetry` `Java` `.NET` | ✔️ Done     |

### Explore our upcoming projects by visiting [this link](https://github.com/tungbq/devops-project/issues?q=is%3Aissue+is%3Aopen+label%3Aproject) ⏩

> Note: issues [#63](https://github.com/tungbq/devops-project/issues/63) and [#88](https://github.com/tungbq/devops-project/issues/88) look like stale duplicates of already-completed projects 08 and 09, and issue [#65](https://github.com/tungbq/devops-project/issues/65) looks like a duplicate of #14 — worth a maintainer pass to close/merge before someone picks them up.

## Contributing

- If you find this repository helpful, kindly consider showing your appreciation by giving it a star ⭐ Thanks! 💖
- See: [CONTRIBUTING.md](./CONTRIBUTING.md)
- Looking for the issue to work on? Check the list of our open issues [**good first issue**](https://github.com/tungbq/devops-project/issues?q=is%3Aissue+is%3Aopen+label%3A%22good+first+issue%22)
- Feel free to open a new issue if you want to request more content about DevOps
