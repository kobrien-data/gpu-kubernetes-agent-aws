# gpu-kubernetes-agent-aws

A GPU-enabled Kubernetes agent on AWS: an **EKS cluster** running a self-hosted LLM
(vLLM on a T4 Spot GPU) and an **AI agent that diagnoses broken pods** — all built
with Terraform and torn down between sessions to stay cheap.

**Tier 1** · single `g4dn.xlarge` Spot GPU · destroy between sessions · target budget **~$20–45/month**.

![Architecture](docs/aws-gpu-agent.jpg)

## What it is

The goal is a small, honest demonstration of the full stack you'd need to run AI
workloads on Kubernetes in the cloud:

1. **Infrastructure as code** — one command builds the cluster, one command destroys it
   and verifies nothing is left billing.
2. **GPU serving** — an NVIDIA T4 node, scaled from zero on demand, serving a quantized
   ~7B model through an OpenAI-compatible endpoint.
3. **An agent** — a read-only service that inspects failing pods (logs, events, describe)
   and explains the likely root cause and fix.
4. **Observability & GitOps** — GPU metrics in Grafana, cluster add-ons managed through Argo CD / Flux.

## Design notes

### Two-stage Terraform state

`infra/bootstrap/` exists to solve the chicken-and-egg problem of remote state: it creates
the S3 bucket that every other stack stores its state in, so it necessarily runs on a
**local backend** itself. The cluster stack then uses that bucket. This keeps state alive
across `make down`, which tears down the cluster but not its state.

- **Native S3 locking** (`use_lockfile = true`, Terraform ≥ 1.10) is used instead of a
  DynamoDB lock table.
- Each stack gets its own state path via the backend `key`, so one bucket cleanly holds
  multiple stacks.

### Partial backend configuration

The cluster backend keeps stable, non-secret values (`key`, `encrypt`, `use_lockfile`) in
`versions.tf`, while the account-specific bucket name and region are passed at init time
via `-backend-config=backend.hcl`. Backend blocks can't reference variables, which is why
these are supplied rather than interpolated.

### No NAT gateway

To hit the budget, the VPC uses **public subnets only** — a NAT gateway adds ~$33/month
plus data fees. The private-subnet + VPC-endpoint alternative is noted in
`docs/decisions.md` for a production build. Security groups stay locked down to compensate.

### Destroy between sessions

The EKS control plane bills ~$0.10/hr and GPU instances far more, so the workflow is
**build → demo → destroy** every session. `make down` deletes `LoadBalancer` Services and
PVCs *before* `terraform destroy` to avoid orphaned load balancers and volumes, and
`make verify-clean` confirms nothing is left behind.

## Roadmap & status

### Week 1 — Foundation (infrastructure as code) 🚧
> One command builds the cluster, one destroys it and verifies nothing is billing.
- [x] **Bootstrap**: S3 state bucket with versioning, encryption, locking — *applied* ✅
- [~] VPC across AZs, public subnets, locked-down SGs 
- [~] EKS cluster (API endpoint restricted to your IP, admin access entry) — 
- [~] IAM roles (control plane + nodes) 
- [~] GPU node group (`g4dn.xlarge` Spot, min 0 / desired 0 / max 1, taint `sku=gpu`) 
- [ ] EKS add-ons incl. `aws-ebs-csi-driver` (+ its IAM role)
- [ ] System node group (`t3.medium` On-Demand, min 1 / max 2)
- [ ] Cluster Autoscaler (scale GPU group from zero)
- [ ] `make up` / `make down` / `make verify-clean` for the cluster stack
- [ ] End-to-end test: `make up` → `kubectl get nodes` → `make down` → `make verify-clean`

### Week 2 — GPU stack ⬜
> A model served from your own T4, with GPU metrics in Grafana.
- [ ] GPU node scales to one; shows `nvidia.com/gpu` capacity
- [ ] NVIDIA GPU Operator via Helm (driver path documented in `docs/decisions.md`)
- [ ] `nvidia-smi` test pod; record cold-start time (request → Spot → Ready → Running)
- [ ] vLLM serving a quantized ~7B model (e.g. Qwen2.5-7B-Instruct-AWQ, fp16, tool calling)
- [ ] In-cluster `ClusterIP` OpenAI-compatible endpoint (no public LB)
- [ ] Prometheus + Grafana + DCGM exporter; GPU utilization/memory/temp dashboard
- [ ] Document Spot interruption behavior (2-minute warning)

### Week 3 — The agent ⬜
> An agent that diagnoses broken pods and explains the fix, read-only.
- [ ] `agent/` service (FastAPI/CLI) calling vLLM's OpenAI-compatible API
- [ ] Read-only ServiceAccount + Role (get/list on pods, events, logs, deployments) — no write verbs
- [ ] Tools: `list_pods`, `describe_pod`, `get_logs`, `get_events`, then `query_prometheus`
- [ ] Secret scrubbing before anything reaches the model
- [ ] Structured output: root cause · evidence · suggested fix · confidence
- [ ] Guardrails: tool-loop limit, max log lines, timeout
- [ ] `chaos/` manifests (CrashLoopBackOff, ImagePullBackOff, OOMKilled, Pending, bad ConfigMap)

### Week 4 — Polish & publish ⬜
> A public repo, an eval table, a demo video, and a short post.
- [ ] Add-ons under GitOps (Argo CD or Flux)
- [ ] Eval table: each chaos scenario run several times, pass/fail + honest failure modes
- [ ] Grafana dashboard with estimated cost summary
- [ ] Architecture diagram finalized
- [ ] Cost breakdown (target vs. actual), cold-start numbers, Spot-interruption section
- [ ] Clean-machine test, 2–3 min demo video, published post

Legend: `[x]` done · `[~]` written, not applied · `[ ]` not started.

## Repository layout

```
infra/
├── bootstrap/   # Stage 0: remote-state S3 bucket (local state, run once) — DONE
└── cluster/     # Stage 1: VPC + EKS + GPU node group (S3 remote state) — in progress
gitops/          # (planned) Argo CD / Flux app definitions
agent/           # (planned) read-only pod-diagnosis agent
chaos/           # (planned) broken-workload manifests for testing the agent
docs/
├── aws-gpu-agent.jpg                # architecture diagram
├── gpu_k8s_agent_task_list_aws.pdf  # full task list this roadmap follows
└── decisions.md                     # (planned) design decisions & tradeoffs
```

## Prerequisites

- Terraform **≥ 1.10**, AWS CLI, `kubectl`, Helm
- AWS account with GPU quota (G/VT On-Demand + Spot) in your target region
- A cheapest-GPU region: `us-east-1` / `us-east-2` (or `ca-central-1`)
- An active AWS Budget with alerts — **do not skip this**

## Usage

### 1. Bootstrap remote state (once)

```bash
cd infra/bootstrap
make up                                   # terraform init + apply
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
terraform init -backend-config=backend.hcl
terraform apply
aws eks update-kubeconfig --name gpu-k8s-agent --region us-east-1
kubectl get nodes
```

### 3. Tear down (every session)

```bash
# cluster: delete LoadBalancer Services + PVCs first, then:
cd infra/cluster && terraform destroy
make verify-clean    # confirm no leftover clusters, instances, EBS, LBs, ENIs, EIPs
```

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

- **GPU quota denied** → retry in `us-east-2` / `us-west-2`, open a support case, or run
  short On-Demand sessions.
- **No Spot capacity** → multiple AZs + `g4dn.2xlarge` fallback, or On-Demand (~$0.53/hr) briefly.
- **Spot interruption mid-demo** → keep everything in Git, rebuild with scripts, record on a stable session.
- **Orphaned resources** → delete LoadBalancer Services and PVCs first; always `make verify-clean`.
- **Cost creep** → never leave the cluster up overnight; avoid NAT; check Billing weekly.
