# Bank of Anthos — DevOps platform

Team DevOps project from School 21. The project takes the open-source Bank of Anthos microservice application through a complete delivery pipeline: container build, tests, security scanning, staging and production deployment.

> This is a team project. The sections below distinguish the team result from my technical contribution.

## What the project demonstrates

- reproducible infrastructure for a k3s Kubernetes cluster;
- GitLab CI/CD with build, test, scan, staging and production stages;
- container image builds with Kaniko, without Docker-in-Docker;
- Helm-based deployments with separate staging and production values;
- Trivy vulnerability scanning with a blocking quality gate;
- Kubernetes RBAC with separate permissions for jobs and deployments;
- infrastructure as code with OpenTofu and Ansible;
- audit configuration for the Kubernetes API and SSH hardening.

## Architecture

The application contains eight containerized components:

```text
User
  |
  v
Frontend -> userservice -> accounts-db
  |
  +---- contacts
  +---- ledgerwriter -> ledger-db
  +---- balancereader
  +---- transactionhistory
```

The delivery environment is split into Kubernetes namespaces:

- `gitlab-runner` — CI runner;
- `staging` — automatic deployment from `develop`;
- `prod` — manual production deployment.

## Pipeline

```text
resolve tag
    -> build 8 images with Kaniko
    -> run Java and Python tests
    -> scan images with Trivy
    -> deploy staging with Helm
    -> deploy production manually
```

The image tag is derived from the commit that changed the application services. The same tag is used for build, scan and deployment, so the pipeline cannot accidentally deploy a different image version.

## My contribution

- developed and configured the GitLab CI/CD pipeline for the Kubernetes environment;
- implemented build, test, functional-check and staging jobs;
- worked with Helm values and Kubernetes deployment configuration;
- configured Kaniko-based image builds and Trivy security scanning;
- applied RBAC and separated runner permissions from deployment permissions;
- worked on reproducible k3s provisioning with OpenTofu and Ansible;
- investigated dependency and base-image vulnerabilities and documented remediation.

## Security notes

Public files contain no private keys, runner tokens or real passwords. Local credentials, registry tokens, JWT keys and notification credentials must be provided through environment variables or Kubernetes Secrets.

See [SECURITY.md](SECURITY.md) for the publication policy.

## Repository structure

```text
.
├── .gitlab-ci.yml
├── ci/                    # CI helper scripts
├── deploy/                # namespaces and RBAC
├── docs/                  # runbook
├── helm/bank-of-anthos/   # Helm chart
├── infra/                 # OpenTofu and Ansible
├── services/              # application services and Dockerfiles
└── REPORT.MD              # project report and evidence
```

## Stack

`Kubernetes` · `k3s` · `Helm` · `GitLab CI/CD` · `GitLab Runner` · `Kaniko` · `Trivy` · `OpenTofu` · `Ansible` · `Docker` · `RBAC`
