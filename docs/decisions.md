# Design decisions

A running log of the non-obvious choices made building this project, and the
trade-offs behind them. Newest decisions at the bottom.

---

## 1. Two-stage Terraform state (bootstrap → cluster)

**Decision:** A separate `infra/bootstrap/` stack creates the S3 state bucket and runs
on a **local backend**; `infra/cluster/` stores its state in that bucket.

**Why:** Remote state needs a bucket to live in, but something has to create the bucket
first — the classic chicken-and-egg. Isolating that one-time setup keeps the main stack
clean and lets cluster state survive `make down`.

**Trade-off:** Bootstrap's own state stays local (not shared). Acceptable because it
rarely changes and holds only the bucket.

## 2. Native S3 state locking (no DynamoDB)

**Decision:** Use `use_lockfile = true` on the S3 backend instead of a DynamoDB lock table.

**Why:** Terraform ≥ 1.10 supports S3-native lockfiles, removing a whole resource
(and its cost/management) that used to be mandatory for safe concurrent applies.

**Trade-off:** Requires Terraform ≥ 1.10 — pinned in `required_version`.

## 3. Partial backend configuration

**Decision:** Keep `key` / `encrypt` / `use_lockfile` in `versions.tf`, but pass the
account-specific `bucket` and `region` at init time via `-backend-config=backend.hcl`.

**Why:** Terraform backend blocks cannot reference variables (the backend is read
before variables are evaluated). Partial config keeps the account-specific bucket name
out of committed source. `backend.hcl` is gitignored.

**Trade-off:** `terraform init` must always be run with `-backend-config` (the `Makefile`
handles this).

## 4. No NAT gateway — public subnets only

**Decision:** Run nodes in **public subnets** with public IPs; no NAT gateway, no
private subnets.

**Why:** A NAT gateway costs ~$33/month plus data-processing fees — a large share of a
$20–45 budget — purely for private-subnet egress. Public subnets + an Internet Gateway
give nodes the outbound access they need (ECR, S3, AWS APIs) for free.

**Trade-off:** Nodes have public IPs and sit on the internet, mitigated by the
EKS-managed cluster security group (no inbound from `0.0.0.0/0`) and keeping all
workloads `ClusterIP`. **For production**, the better pattern is private subnets with
VPC endpoints (S3 gateway + interface endpoints for ECR/STS/etc.) — more secure, and
cheaper than NAT at low traffic. Revisit if this leaves Tier 1.

## 5. Rely on the EKS-managed cluster security group (no custom node SG)

**Decision:** Skip a hand-written node security group and launch template; let EKS
attach its auto-created cluster security group to the managed node groups.

**Why:** The EKS cluster SG already permits exactly node↔control-plane and node↔node
traffic and nothing inbound from the internet — i.e. it is already locked down. A custom
SG would add resources for little gain at this tier.

**Trade-off:** Lose the chance to force IMDSv2 (`http_tokens = required`) via a launch
template; inherit the EKS default instead. Acceptable for a learning project; add a
minimal launch template later if IMDSv2 enforcement is wanted.

## 6. EKS API authentication mode + access entries

**Decision:** Set `authentication_mode = "API"` and grant admin via an
`aws_eks_access_entry` + access-policy association, rather than the legacy `aws-auth`
ConfigMap.

**Why:** Access entries are the current AWS-recommended approach — managed through the
EKS API/Terraform, no in-cluster ConfigMap to edit, and harder to lock yourself out of.

**Trade-off:** None meaningful for new clusters.

## 7. Cluster stack stays pure AWS (no kubernetes/helm providers)

**Decision:** `infra/cluster/` manages only AWS resources (`aws` + `tls` providers).
In-cluster installs (GPU Operator, autoscaler, monitoring, agent) are applied
separately, not from this Terraform stack.

**Why:** The `kubernetes`/`helm` providers would need the cluster to exist before they
can initialise, creating a provider chicken-and-egg within a single apply. Keeping the
stack AWS-only avoids that and keeps a clean boundary: Terraform owns infra, GitOps owns
in-cluster state.

**Trade-off:** In-cluster components live outside Terraform (planned for GitOps in
Week 4). See decision #9.

## 8. GPU node group — Spot, scale-to-zero, tainted

**Decision:** GPU group is `capacity_type = "SPOT"`, `desired = 0` / `min = 0`, tainted
`nvidia.com/gpu`, with cluster-autoscaler `node-template` tags for scale-from-zero.
A separate always-on `t3.medium` On-Demand **system** group runs everything else.

**Why:** GPU time is the dominant cost. Spot is ~half the On-Demand price, and
scale-to-zero means no GPU bill when idle. The taint keeps non-GPU pods off the
expensive nodes; the always-on system group gives CoreDNS/monitoring/the autoscaler a
stable home so the GPU group can safely sit at zero.

**Trade-off:** Spot can be interrupted (2-minute warning) and may lack capacity — handle
with multi-AZ, a `g4dn.2xlarge` fallback, or a brief On-Demand switch for demos.
Scale-from-zero also depends on the node-template tags being correct (and, in practice,
on the Cluster Autoscaler being installed — pending).

## 9. gp3 StorageClass created by hand (for now)

**Decision:** The default `gp3` StorageClass (provisioner `ebs.csi.aws.com`,
`WaitForFirstConsumer`) is applied with `kubectl`, not Terraform.

**Why:** Modern EKS ships no default StorageClass; the EBS CSI add-on installs only the
driver. A StorageClass is in-cluster state, which this project deliberately keeps out of
the AWS-only cluster stack (decision #7).

**Trade-off:** It does not survive a `make down` / rebuild and must be re-applied. This
is exactly the kind of manifest that moves into GitOps (Argo CD / Flux) in Week 4, after
which it is reapplied automatically.

## 10. Public EKS API endpoint enabled

**Decision:** `endpoint_public_access = true` on the control plane.

**Why:** Convenient for a learning project — `kubectl` works from anywhere without a
bastion or VPN.

**Trade-off:** The API server is reachable from the internet (still IAM-authenticated).
**For production**, restrict with `public_access_cidrs` (e.g. your IP) or go fully
private. Noted as a known gap.

## 11. Cluster Autoscaler installed from the Makefile, after apply

**Decision:** `make up` runs `terraform apply`, refreshes kubeconfig, and then runs
`helm upgrade --install` for the Cluster Autoscaler using
`gitops/cluster-autoscaler/values.yaml`. Chart `9.61.0` (Cluster Autoscaler `1.37.0`)
is pinned to match the EKS `1.37` control plane.

**Why:** Decision #7 rules out the Terraform `helm`/`kubernetes` providers, which
initialise before the cluster exists on a fresh apply. Calling Helm from the Makefile
*after* `terraform apply` avoids that chicken-and-egg while still making `make up` a
one-command rebuild. Cluster-specific values (`autoDiscovery.clusterName`, `awsRegion`,
and the IRSA role ARN from `terraform output cluster_autoscaler_role_arn`) are passed
with `--set` so account/region details stay out of Git (same spirit as decision #3).

**Trade-off:** The release is still applied imperatively rather than reconciled by
GitOps; Argo CD/Flux can adopt the same `values.yaml` in Week 4. Cluster Autoscaler
creates no load balancers or EBS volumes, so `make down` only scales its deployment to
zero (best-effort) to stop it racing ASG deletion during `terraform destroy`.

## 12. EKS 1.37 and version alignment

**Decision:** Run EKS **`1.37`** (standard support through Nov 2027) and keep the
surrounding components on versions validated against it:

- **Cluster Autoscaler:** chart `9.61.0` (app `1.37.0`), matching the K8s minor.
- **Node AMIs:** `AL2023_x86_64_STANDARD` / `AL2023_x86_64_NVIDIA` (AL2 is retired).
- **EKS add-ons:** unpinned in `eks.tf`, so EKS resolves the default compatible build
  for `1.37` (`vpc-cni`, `coredns`, `kube-proxy`, `eks-pod-identity-agent`,
  `aws-ebs-csi-driver`).
- **GPU Operator (Week 2):** `v26.7.x`, which supports EKS K8s `1.33–1.37` and the T4.

**Why:** EKS `1.31` reached end of support, and `1.32`–`1.34` had already entered paid
extended support. `1.37` gives the longest standard-support runway and is the newest
minor with a matching Cluster Autoscaler release (`1.37.0`) and GPU Operator support.

**Trade-off:** Running the newest K8s minor means some third-party charts lag a few
weeks behind new releases. NVIDIA's EKS validation matrix lists Ubuntu rather than
Amazon Linux 2023; on `AL2023_x86_64_NVIDIA` the GPU Operator must run with
`driver.enabled=false` so it uses the AMI's preinstalled driver and toolkit. Revisit
before Nov 2027 (or bump `cluster_version` and `CA_CHART_VERSION` together earlier).
