# HiveBox Global Temperature API

HiveBox is a cloud-native Node.js application that aggregates global environmental sensor data from the OpenSenseMap API, processes temperature readings, and exposes them via REST APIs.

It demonstrates modern backend engineering + DevOps practices, including containerisation, Kubernetes deployment, CI/CD automation, observability, and AWS cloud infrastructure.


Architecture diagram:

![HiveBox Architecture](./images/hivebox-diagram.png)

---

# Features

- REST API (Express.js)
- Global temperature aggregation (OpenSenseMap)
- Redis / Valkey caching layer
- Prometheus metrics endpoint
- Scheduled data archiving (cron jobs)
- S3-compatible storage (MinIO)
- Docker containerisation
- Kubernetes + Helm deployment
- GitHub Actions CI/CD pipeline
- Amazon EKS deployment
- Health & version endpoints

---

# Architecture Overview

Users → HiveBox API (Node.js)

API integrates with:
- OpenSenseMap API
- Redis Cache
- MinIO Storage
- Prometheus Metrics

CI/CD Pipeline:
GitHub Actions → Docker → GHCR → Helm → Amazon EKS

---

# Tech Stack

## Backend
- Node.js
- Express.js

## DevOps / Cloud
- Docker
- Kubernetes
- Helm
- AWS EKS
- Terraform
- GitHub Actions
- GHCR (GitHub Container Registry)

## Observability
- Prometheus

## Storage & Cache
- Redis / Valkey
- MinIO (S3-compatible)

---

# API Endpoints

| Endpoint     | Description                          |
|--------------|--------------------------------------|
| `/temperature` | Global average temperature (24h)   |
| `/metrics`     | Prometheus metrics endpoint        |
| `/version`     | Application version info            |
| `/store`       | Archive data to object storage     |

---

# CI/CD Pipeline

**App (`.github/workflows/app.yaml`)**

1. Install, lint and test the application; lint the Helm chart
2. Build the Docker image and smoke-test it
3. Push the image to GHCR, tagged with the commit SHA (main only)
4. Deploy to Amazon EKS with Helm, using GitHub OIDC (no stored AWS keys)

**Infrastructure (`.github/workflows/infra.yaml`)**

- Pull requests: `terraform fmt`, `init` and `validate` only, with no AWS access
- `main`: `terraform plan`, then apply exactly that plan, using GitHub OIDC

---

# Security

- **No AWS keys in GitHub.** Workflows request a GitHub OIDC token, and AWS
  exchanges it for credentials that expire within an hour.
- **Only this repository's `main` branch** can assume the CI roles (the trust
  policy checks the token's `sub` and `aud` claims). Pull requests and forks cannot.
- **Least-privilege deploy role:** in AWS it may only call `eks:DescribeCluster`
  on this one cluster; in Kubernetes an EKS access entry gives it edit rights in
  the `hivebox` namespace only.
- **GHCR** is pushed to with the run's own short-lived `GITHUB_TOKEN`
  (`packages: write`), only from `main`.
- Every job starts with read-only `contents` permission and asks for more only
  where needed.
- The container runs as a **non-root user** with a read-only filesystem and all
  Linux capabilities dropped.
- `helm --atomic` rolls back automatically if new pods don't become ready.

---

# Monitoring

kube-prometheus-stack (installed by Terraform) runs Prometheus, Grafana,
Alertmanager, node-exporter and kube-state-metrics.

- **Application:** the Helm chart adds a `ServiceMonitor` for `/metrics` and a
  **HiveBox** Grafana dashboard: request rate, 5xx error rate, p50/p95 latency
  per route, global temperature and S3 archive results.
- **Infrastructure:** node CPU, memory and disk, pod restarts and resource use,
  through the dashboards that come with the stack.
- **Alerts:** app down, error rate above 5%, p95 latency above 2 s, S3 archiving failing.

Open Grafana (it is not exposed to the internet):

```bash
terraform -chdir=terraform output -raw grafana_admin_password
kubectl port-forward -n monitoring svc/kube-prometheus-stack-grafana 3001:80
# http://localhost:3001, user "admin"
```

---

# Deployment

- Infrastructure: Terraform (AWS): VPC, EKS, GitHub OIDC roles, monitoring stack
- Application: Helm on EKS (`charts/hivebox`), with Valkey
- Observability: Prometheus, Grafana, Alertmanager

### First-time setup

The CI roles are created by Terraform, so the first apply runs from your machine
with your own AWS login. The S3 state bucket `hivebox-terraform-state` and the
DynamoDB table `hivebox-terraform-locks` must already exist.

```bash
cd terraform
terraform init
terraform apply -var='cluster_admin_arns=["<your IAM user ARN>"]'
terraform output
```

Then in GitHub, under **Settings → Secrets and variables → Actions → Variables**, add:

| Variable | Value |
|---|---|
| `AWS_ROLE_ARN` | `github_deploy_role_arn` output |
| `AWS_TERRAFORM_ROLE_ARN` | `github_terraform_role_arn` output |
| `CLUSTER_ADMIN_ARNS` | `["<your IAM user ARN>"]`, so CI applies keep your kubectl access |

Make the GHCR package public (**your profile → Packages → hivebox → Package
settings**), then push to `main`. The old `AWS_ACCESS_KEY_ID` and
`AWS_SECRET_ACCESS_KEY` secrets are no longer used and can be deleted.

### Tear down

The cluster, two t3.medium nodes and the monitoring stack cost roughly
**$5 a day**.

```bash
helm uninstall hivebox -n hivebox
terraform -chdir=terraform destroy
```

Delete the `AWS_ROLE_ARN` and `AWS_TERRAFORM_ROLE_ARN` variables afterwards, so
the CI deploy and apply jobs are skipped while there is no cluster.

---

# Author

Abdullahi Mohamed Mohamoud  
Computer Science Graduate — Queen Mary University of London