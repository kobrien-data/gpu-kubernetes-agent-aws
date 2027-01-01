# gpu-kubernetes-agent-aws

A GPU-enabled Kubernetes agent on AWS: an **EKS cluster** running a self-hosted LLM
(vLLM on a T4 Spot GPU) and an **AI agent that diagnoses broken pods** — all built
with Terraform and torn down between sessions to stay cheap.

**Tier 1** · single `g4dn.xlarge` Spot GPU · destroy between sessions · target budget **~$20–45/month**.

![Architecture](docs/aws-gpu-agent.jpg)

## What it is

A small, honest demonstration of the full stack needed to run AI workloads on
Kubernetes in the cloud:

1. **Infrastructure as code** — one command builds the cluster, one destroys it and verifies nothing is left billing.
2. **GPU serving** — an NVIDIA T4 node, scaled from zero on demand, serving a quantized ~7B model through an OpenAI-compatible endpoint.
3. **An agent** — a read-only service that inspects failing pods (logs, events, describe) and explains the likely root cause and fix.
4. **Observability & GitOps** — GPU metrics in Grafana, cluster add-ons managed through Argo CD / Flux.

Design decisions and their trade-offs are recorded in [docs/decisions.md](docs/decisions.md).

## Status

**Week 1 (foundation) is complete and tested.** The cluster builds, the system node
joins, add-ons run, DNS resolves, and dynamic storage provisions via the EBS CSI
driver (IRSA verified end-to-end). GPU validation is deferred to Week 2 (needs the
GPU Operator + autoscaler).

| Component | State |
|---|---|
| Bootstrap — S3 remote-state bucket (versioned, encrypted, S3-native lock) | ✅ Applied |
| VPC — public subnets across AZs, IGW, no NAT | ✅ Applied & tested |
| EKS control plane — API auth, OIDC/IRSA, access entries | ✅ Applied & tested |
| IAM — control-plane + node roles, EBS CSI & autoscaler IRSA roles | ✅ Applied & tested |
| Add-ons — vpc-cni, coredns, kube-proxy, eks-pod-identity-agent, aws-ebs-csi-driver | ✅ Running |
| Node groups — system (`t3.medium`) + GPU (`g4dn.xlarge` Spot, scale-to-zero) | ✅ system tested · GPU pending Week 2 |
| `make up` / `down` / `verify-clean` | ✅ Working |
| Cluster Autoscaler | 🚧 Automated in `make up` via Helm (chart `9.61.0` / CA `1.37.0`); live scale-from-zero test pending |
| NVIDIA GPU Operator + vLLM + monitoring | ⬜ Week 2 |
| Diagnostic agent + chaos manifests | ⬜ Week 3 |
| GitOps + eval + publish | ⬜ Week 4 |

## Repository layout

```
infra/
├── bootstrap/   # Stage 0: remote-state S3 bucket (local state, run once)
│   └── Makefile #   make up / down / verify-clean
└── cluster/     # Stage 1: VPC + EKS + node groups (S3 remote state)
    ├── Makefile #   make up / down / verify-clean / kubeconfig
    └── backend.hcl  # bucket + region for the S3 backend (gitignored)
gitops/
└── cluster-autoscaler/ # Helm values for Cluster Autoscaler (Argo CD/Flux in Week 4)
agent/           # (planned) read-only pod-diagnosis agent
chaos/           # (planned) broken-workload manifests
docs/
├── aws-gpu-agent.jpg                # architecture diagram
└── decisions.md                     # design decisions & trade-offs
```

## Design notes

### Two-stage Terraform state
`infra/bootstrap/` creates the S3 bucket that every other stack stores its state in,
so it runs on a **local backend** itself; the cluster stack then uses that bucket.
State survives `make down`. **Native S3 locking** (`use_lockfile`, Terraform ≥ 1.10)
replaces a DynamoDB lock table, and each stack gets its own state path via the
backend `key`.

### Partial backend configuration
The cluster backend keeps stable, non-secret values (`key`, `encrypt`, `use_lockfile`)
in `versions.tf`; the account-specific bucket name and region are passed at init time
via `-backend-config=backend.hcl`. Backend blocks can't reference variables, which is
why these are supplied rather than interpolated.

### Cluster Autoscaler via Makefile + Helm
`make up` installs Cluster Autoscaler with `helm upgrade --install` *after*
`terraform apply` finishes, keeping the Terraform stack AWS-only (no provider
chicken-and-egg). It pulls the cluster name, region, and `cluster_autoscaler_role_arn`
from Make variables and `terraform output`, so no account IDs are committed. Re-run
just this step with `make autoscaler`. See decision #11 in
[docs/decisions.md](docs/decisions.md).

### No NAT gateway
The VPC uses **public subnets only** — a NAT gateway adds ~$33/month. Nodes get public
IPs but are protected by the EKS-managed cluster security group (no inbound from the
internet), and all workloads stay `ClusterIP`. The private-subnet + VPC-endpoint
alternative is recorded in [docs/decisions.md](docs/decisions.md).

### Destroy between sessions
The EKS control plane bills ~$0.10/hr and GPU instances far more, so the workflow is
**build → demo → destroy** every session. `make down` deletes `LoadBalancer` Services
and PVCs *before* `terraform destroy` to avoid orphaned load balancers and volumes, and
`make verify-clean` queries AWS directly to confirm nothing is left behind.

## Prerequisites

- Terraform **≥ 1.10**, AWS CLI, `kubectl`, Helm
- AWS account with GPU quota (G/VT On-Demand + Spot) in your target region
- A cheapest-GPU region: `us-east-1` / `us-east-2` (or `ca-central-1`)
- An active AWS Budget with alerts — **do not skip this**

## Usage

### 1. Bootstrap remote state (once)

```bash
cd infra/bootstrap
make up
terraform output -raw state_bucket_name   # note this for the next step
```

### 2. Deploy the cluster

Put the bucket name in `infra/cluster/backend.hcl`:

```hcl
bucket = "gpu-k8s-agent-tfstate-<ACCOUNT_ID>"
region = "us-east-1"
```

```bash
cd infra/cluster
make up             # terraform init + apply (~15-20 min), kubeconfig, Cluster Autoscaler
kubectl get nodes   # expect one Ready t3.medium system node
kubectl -n kube-system get deploy cluster-autoscaler   # expect 1/1 Ready
```

### 3. Tear down (every session)

```bash
make down           # delete LB Services + PVCs, then terraform destroy
make verify-clean   # must print "CLEAN"
```

## Configuration

| Variable | Stack | Default | Description |
|---|---|---|---|
| `region` | both | `us-east-1` | AWS region |
| `cluster_name` | cluster | `gpu-k8s-agent` | EKS cluster name |
| `cluster_version` | cluster | `1.37` | Kubernetes version (standard support through Nov 2027) |
| `vpc_cidr` | cluster | `10.0.0.0/16` | VPC CIDR |
| `az_count` | cluster | `2` | Availability Zones (min 2) |
| `system_instance_type` | cluster | `t3.medium` | Always-on system node group |
| `gpu_instance_type` | cluster | `g4dn.xlarge` | GPU node group (1x T4) |

Aligned versions (see decision #12 in [docs/decisions.md](docs/decisions.md)):

| Component | Version |
|---|---|
| EKS / node AMIs | `1.37` on `AL2023_x86_64_STANDARD` & `AL2023_x86_64_NVIDIA` |
| Cluster Autoscaler | Helm chart `9.61.0` (app `1.37.0`) |
| EKS add-ons | Default `1.37`-compatible builds (resolved by EKS) |
| NVIDIA GPU Operator (Week 2) | `v26.7.x` with `driver.enabled=false` on the NVIDIA AMI |

## Cost

Destroy between sessions — the control plane and GPU bill by the hour.

| Item | Approx. cost |
|---|---|
| EKS control plane | ~$0.10/hr |
| `g4dn.xlarge` On-Demand | ~$0.526/hr |
| `g4dn.xlarge` Spot (us-east-1) | ~$0.21–0.27/hr |
| NAT gateway | avoided (~$33/mo saved) |
| **Target budget** | **~$20–45/month** |

Prices are approximate — verify in the AWS Pricing Calculator.

## Risks & fallbacks

- **GPU quota denied** → retry in `us-east-2` / `us-west-2`, open a support case, or run short On-Demand sessions.
- **No Spot capacity** → multiple AZs + `g4dn.2xlarge` fallback, or On-Demand (~$0.53/hr) briefly.
- **Spot interruption mid-demo** → keep everything in Git, rebuild with scripts, record on a stable session.
- **Orphaned resources** → delete LoadBalancer Services and PVCs first; always `make verify-clean`.
- **Cost creep** → never leave the cluster up overnight; avoid NAT; check Billing weekly.
