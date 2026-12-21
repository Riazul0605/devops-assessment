# DevOps Engineer Assessment – FastAPI End-to-End

A local-first implementation of the seven mandatory assessment steps. It uses Windows 11 + WSL2 Ubuntu, Docker, Docker Hub, GitHub Actions, LocalStack, Terraform, Kind, Prometheus, Grafana, Loki, Alloy, Node Exporter, cAdvisor, and Bash.

> **AWS limitation disclosure:** LocalStack is an AWS API simulator. It does not create genuine AWS infrastructure. EC2 instance boot, IAM enforcement, AWS networking, CloudWatch agent delivery, and GitHub-to-AWS OIDC are not proven by this project. Do not describe LocalStack results as a successful AWS deployment. The repository includes Terraform intended for LocalStack API testing and documents the changes required for real AWS.

## 0. Architecture

```mermaid
flowchart TD
  A[GitHub source] --> B[GitHub Actions PR CI]
  B --> C[Lint + Tests + Coverage]
  B --> D[Hadolint + ShellCheck + Trivy]
  C --> E[Build multi-arch image]
  D --> E
  E --> F[Docker Hub]
  F --> G[Self-hosted GitHub runner on local Ubuntu VM]
  G --> H[Docker Compose deploy + /health smoke test]
  H --> I[Rollback to previous image on failure]
  A --> J[Terraform]
  J --> K[LocalStack AWS API simulation]
  A --> L[Kind Kubernetes]
  H --> M[FastAPI]
  M --> N[Prometheus]
  O[Node Exporter + cAdvisor] --> N
  M --> P[Docker JSON logs]
  P --> Q[Grafana Alloy]
  Q --> R[Loki]
  N --> S[Grafana]
  R --> S
```

## 1. Prerequisites (WSL2 Ubuntu)

Install Docker Desktop on Windows and enable **Settings → Resources → WSL Integration** for your Ubuntu distribution. In WSL:

```bash
sudo apt update
sudo apt install -y git curl unzip jq make ca-certificates gnupg lsb-release python3 python3-venv python3-pip shellcheck
docker version
docker compose version
```

Install Terraform (HashiCorp apt repository) and AWS CLI v2 using their official installation instructions:
- https://developer.hashicorp.com/terraform/install
- https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html

Install kubectl and Kind using official instructions:
- https://kubernetes.io/docs/tasks/tools/
- https://kind.sigs.k8s.io/docs/user/quick-start/

Use Docker Desktop's Docker Engine from WSL. Do not install a second Docker daemon inside WSL unless you intentionally configure it.

## 2. Application and containerization

```bash
cp .env.example .env
# Edit .env and set a strong local Grafana password.
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements-dev.txt
ruff check app tests
pytest --cov=app --cov-report=term-missing
docker compose up -d --build
curl http://localhost:8080/
curl http://localhost:8080/health
curl http://localhost:8080/metrics
```

The application reads `APP_VERSION`, `ENVIRONMENT`, `LOG_LEVEL`, and `PORT` from environment variables. JSON logs go to stdout. Uvicorn handles SIGTERM and completes its graceful shutdown lifecycle. Docker runs as non-root, with a read-only root filesystem and a writable `/tmp` tmpfs.

The final image is based on a pinned Python patch release and Debian slim. It is not distroless; this is a deliberate compatibility/debuggability trade-off. Check actual size after building:

```bash
docker image ls
docker image inspect local/devops-assessment:1.0.0 --format '{{.Size}}'
```

## 3. CI/CD – GitHub Actions + Docker Hub

Create a Docker Hub access token and add GitHub repository Actions secrets:
- `DOCKERHUB_USERNAME`
- `DOCKERHUB_TOKEN`

PR workflows run tests/coverage, Ruff, Hadolint, ShellCheck, Docker build, and Trivy CRITICAL scanning. Push to `main` builds and pushes `linux/amd64` and `linux/arm64` images with SHA and version tags, using GitHub Actions layer cache.

### Local VM deployment runner

GitHub-hosted runners cannot reach a private VM on your laptop. Install a GitHub self-hosted runner on the local Ubuntu VM and label it `devops-local-vm`. Follow GitHub's repository **Settings → Actions → Runners → New self-hosted runner** instructions; copy the exact commands GitHub generates. Run it as a service using the generated `svc.sh` instructions.

On the VM, clone this repository into `$HOME/devops-assessment`, ensure Docker Compose is installed, and ensure the runner account can use Docker. Add the Docker Hub secrets to GitHub. The workflow deploys the SHA image and rolls back to the previously recorded tag if `/health` fails.

**Runner security:** Use a dedicated low-privilege VM account, do not run untrusted pull-request jobs on the self-hosted runner, restrict repository access, and keep the runner updated. A self-hosted runner is a privileged deployment boundary.

For the first deployment, create the file `.deployed-image-tag` with a known working image tag (for example `v1.0.0`) and ensure that tag exists in Docker Hub. Configure `DEPLOY_DIR` as a runner environment variable if the checkout/deployment directory differs.

## 4. Terraform + LocalStack

```bash
docker compose -f localstack-compose.yml up -d
aws --endpoint-url=http://localhost:4566 --region us-east-1 s3 mb s3://devops-tf-state
cd terraform
terraform init -backend=false
terraform fmt -recursive
terraform validate
terraform plan
```

The provided Terraform describes a VPC, subnet, internet gateway, route table, security group, IAM role/profile, CloudWatch log group, and EC2 resource. LocalStack support varies by edition and service/version. The placeholder AMI is not a bootable real-world AMI; it is only a placeholder for API/provider experiments. Treat a successful plan as validation, not as a live EC2 deployment.

For remote-state testing, copy `backend.hcl.example` to `backend.hcl`, create the S3 bucket, and run:

```bash
terraform init -reconfigure -backend-config=backend.hcl
terraform plan
```

Terraform >=1.10 supports S3 native lockfiles via `use_lockfile=true`. Confirm LocalStack supports the lock object operations before claiming state locking is demonstrated. Never commit state files or backend credentials.

### What changes for real AWS

- Remove LocalStack endpoints and test credentials.
- Authenticate using AWS IAM Identity Center / AWS CLI profiles locally, or GitHub OIDC for GitHub Actions.
- Use a valid regional AMI, real subnet routing, NAT/public IP design, and tightly restricted ingress.
- Attach a least-privilege instance role and configure CloudWatch Agent to ship Docker logs.
- Use a real S3 backend with native lockfile or a supported locking design.
- Test `terraform plan` and `apply` in a dedicated AWS account and destroy resources after the assessment.

## 5. Kubernetes – Kind

Build and push a Docker Hub image first. Replace the image placeholder in `k8s/deployment.yaml` with your Docker Hub username and tag.

```bash
kind create cluster --name devops-assessment
kubectl apply -k k8s/
kubectl get all -n devops-assessment
kubectl port-forward -n devops-assessment svc/devops-app 8081:80
curl http://localhost:8081/health
```

For HPA, install Metrics Server configured for Kind (use the official Metrics Server installation documentation and the Kind-specific insecure TLS workaround only in this local cluster), then:

```bash
kubectl top pods -n devops-assessment
kubectl get hpa -n devops-assessment
```

Rolling update and rollback:

```bash
kubectl set image deployment/devops-app app=YOUR_DOCKERHUB_USER/devops-assessment:v1.0.1 -n devops-assessment
kubectl rollout status deployment/devops-app -n devops-assessment
kubectl rollout undo deployment/devops-app -n devops-assessment
kubectl rollout history deployment/devops-app -n devops-assessment
```

Ingress is supplied as an optional manifest. Install an ingress controller before applying it. Port-forwarding is the default documented local access path.

Kubernetes Secrets: `secret.example.yaml` is a template only and is excluded from Kustomize. Create actual secrets out-of-band; never commit base64-encoded credentials. In production EKS, use AWS Load Balancer Controller or another ingress controller, External Secrets/Secrets Manager, IRSA or EKS Pod Identity, managed node groups/Karpenter, and cluster autoscaling.

## 6. Observability

Set `GRAFANA_ADMIN_PASSWORD` in `.env`, then:

```bash
docker compose -f docker-compose.yml -f docker-compose.monitoring.yml up -d --build
```

Open http://localhost:3000. Prometheus, Loki, Alloy, Node Exporter and cAdvisor are internal-only; Grafana is the only monitoring service published to the host.

Provisioned dashboards:
- Application: request rate, error ratio, p50/p95 latency, related logs.
- Host: CPU, memory, disk, network.
- Containers: CPU, memory, memory/limit.

Prometheus retention is 15 days; Loki retention is 7 days. Alert rules cover app down (1m), error ratio >5% (5m), disk >80% (5m), and container memory >90% of limit (5m). The thresholds are starter values: tune them using baseline load and capacity testing.

Alloy uses Docker discovery and parses JSON log fields. `level` is retained as a label; request path is parsed but not promoted to a Loki label to avoid high cardinality. Docker socket access is highly privileged even when mounted read-only. Node Exporter mounts host root read-only; cAdvisor is privileged and mounts host kernel/container paths. These privileges are needed for host/container metrics and should be isolated to a trusted local environment.

Dashboard screenshots should be captured from your running Grafana instance and added to `docs/screenshots/` before final submission.

### Error spike investigation

1. In the Application dashboard, correlate the error ratio and request rate.
2. Select the time range where the error spike began.
3. Inspect the related Loki panel and filter `level="error"` or the application container.
4. Use request path and timestamp from JSON log fields to identify the failing operation.
5. Compare latency p95 and deployment time; inspect container CPU/memory and host saturation.
6. Reproduce with `curl` or a test, fix the issue, deploy a new immutable SHA tag, and verify the metrics return to baseline.

## 7. Linux automation

```bash
chmod +x scripts/system_health.sh
./scripts/system_health.sh
./scripts/system_health.sh --json
./scripts/system_health.sh --disk 80 --cpu 90 --mem 85
shellcheck scripts/system_health.sh
```

Exit codes: 0 healthy, 1 warning, 2 invalid invocation/critical execution failure. For production, consider separate critical thresholds and test the script under restricted permissions. Enable the supplied systemd timer by copying the unit files into `/etc/systemd/system/`, adjusting paths, then:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now healthcheck.timer
systemctl list-timers healthcheck.timer
```

## 8. Security and design decisions

- Multi-stage Docker build; pinned base image; non-root runtime; read-only root FS.
- Immutable Git SHA tags plus semantic release tags; never deploy `latest` alone.
- Trivy blocks CRITICAL vulnerabilities. Review exceptions rather than blindly suppressing findings.
- No credentials in source control; GitHub secrets for registry credentials; Kubernetes Secret values created out-of-band.
- Grafana is the only published monitoring port.
- LocalStack is a simulator and is not evidence of actual AWS security or availability.
- Docker socket and cAdvisor access are privileged; use only on a trusted host.
- For a small assessment, EC2 + Compose is simpler than EKS; Kind demonstrates Kubernetes knowledge without managed-cluster cost.

## 9. Rough AWS monthly cost estimate

A production estimate depends on region, instance family, disk, data transfer, log ingestion, and uptime. This repository intentionally does not deploy billable AWS resources. Obtain a region-specific estimate with AWS Pricing Calculator before provisioning. Free Tier eligibility and pricing change; do not assume every service is free.

## 10. What I would improve with more time

- Replace placeholder AMI with data-source lookup and complete EC2 bootstrap.
- Add real CloudWatch Agent configuration and integration tests.
- Add image SBOM and Cosign signing/verification.
- Add staging/production Kustomize overlays and Helm packaging.
- Add Alertmanager routing and synthetic uptime checks.
- Add integration tests for Terraform against a disposable AWS account.
- Add load testing and SLO-based alert thresholds.

## 11. AI usage disclosure

AI assistance was used to scaffold code and documentation. The author must review, run, test, understand, and be able to explain every configuration and command before submission.

## 12. Final evidence checklist

- [ ] PR CI successful, including coverage and lint.
- [ ] Trivy scan successful with no CRITICAL findings.
- [ ] Multi-architecture Docker Hub manifest exists.
- [ ] Local VM deployment workflow and `/health` smoke test successful.
- [ ] Rollback tested.
- [ ] Terraform validate/plan output saved; LocalStack limitation disclosed.
- [ ] Kind has two ready replicas; HPA metrics available.
- [ ] Rolling update and `kubectl rollout undo` demonstrated.
- [ ] All six observability components running.
- [ ] Three dashboard screenshots saved.
- [ ] Four alert rules loaded.
- [ ] ShellCheck clean; health script exit codes tested.
- [ ] README updated with actual commands, outputs, image size, and evidence.
