# Makefile for the cluster stack (VPC + EKS + GPU/system node groups).
#
#   make up            - init (remote backend) + apply
#   make down          - delete k8s-managed AWS resources, THEN terraform destroy
#   make verify-clean  - AWS CLI sweep for orphaned resources that outlive destroy
#   make kubeconfig    - point kubectl at the cluster
#
# Override any of these on the command line, e.g. `make up REGION=us-east-2`.

TERRAFORM      ?= terraform
KUBECTL        ?= kubectl
AWS            ?= aws
CLUSTER_NAME   ?= gpu-k8s-agent
REGION         ?= us-east-1
BACKEND_CONFIG ?= backend.hcl

.PHONY: up down verify-clean kubeconfig

## up: wire the S3 backend, then build the cluster.
up:
	$(TERRAFORM) init -input=false -backend-config=$(BACKEND_CONFIG)
	$(TERRAFORM) apply -input=false -auto-approve

## kubeconfig: configure kubectl for this cluster.
kubeconfig:
	$(AWS) eks update-kubeconfig --name $(CLUSTER_NAME) --region $(REGION)

## down: Kubernetes creates AWS resources (ELBs from LoadBalancer Services, EBS
## volumes from PVCs) that Terraform never sees. Delete those FIRST, or
## `terraform destroy` orphans them and they keep billing. The kubectl steps are
## best-effort (prefixed with `-`) so a missing/already-gone cluster doesn't block
## the destroy.
down:
	-$(AWS) eks update-kubeconfig --name $(CLUSTER_NAME) --region $(REGION)
	-$(KUBECTL) get svc -A \
		-o jsonpath='{range .items[?(@.spec.type=="LoadBalancer")]}{.metadata.namespace} {.metadata.name}{"\n"}{end}' 2>/dev/null \
		| while read ns name; do [ -n "$$name" ] && $(KUBECTL) -n $$ns delete svc $$name --wait; done
	-$(KUBECTL) delete pvc --all --all-namespaces --wait 2>/dev/null
	$(TERRAFORM) destroy -input=false -auto-approve

## verify-clean: confirm nothing billable survived the destroy. Terraform state
## only tracks what Terraform made, so this asks AWS directly. Fails (exit 1) if
## anything is found.
verify-clean:
	@echo "Sweeping $(REGION) for leftovers tied to '$(CLUSTER_NAME)'..."
	@fail=0; \
	eks=$$($(AWS) eks list-clusters --region $(REGION) \
		--query "clusters[?@=='$(CLUSTER_NAME)']" --output text); \
	if [ -n "$$eks" ]; then echo "  EKS cluster present: $$eks"; fail=1; fi; \
	ec2=$$($(AWS) ec2 describe-instances --region $(REGION) \
		--filters "Name=tag:kubernetes.io/cluster/$(CLUSTER_NAME),Values=owned,shared" \
		          "Name=instance-state-name,Values=pending,running,stopping,stopped" \
		--query "Reservations[].Instances[].InstanceId" --output text); \
	if [ -n "$$ec2" ]; then echo "  EC2 instances present: $$ec2"; fail=1; fi; \
	vols=$$($(AWS) ec2 describe-volumes --region $(REGION) \
		--filters "Name=tag:kubernetes.io/cluster/$(CLUSTER_NAME),Values=owned,shared" \
		--query "Volumes[].VolumeId" --output text); \
	if [ -n "$$vols" ]; then echo "  EBS volumes present: $$vols"; fail=1; fi; \
	eips=$$($(AWS) ec2 describe-addresses --region $(REGION) \
		--query "Addresses[?AssociationId==null].PublicIp" --output text); \
	if [ -n "$$eips" ]; then echo "  Unassociated Elastic IPs (review): $$eips"; fail=1; fi; \
	albs=$$($(AWS) elbv2 describe-load-balancers --region $(REGION) \
		--query "LoadBalancers[].LoadBalancerName" --output text 2>/dev/null); \
	if [ -n "$$albs" ]; then echo "  ALB/NLB load balancers (review): $$albs"; fail=1; fi; \
	clbs=$$($(AWS) elb describe-load-balancers --region $(REGION) \
		--query "LoadBalancerDescriptions[].LoadBalancerName" --output text 2>/dev/null); \
	if [ -n "$$clbs" ]; then echo "  Classic load balancers (review): $$clbs"; fail=1; fi; \
	if [ $$fail -eq 0 ]; then \
		echo "CLEAN: no leftover cluster resources found."; \
	else \
		echo "NOT CLEAN: investigate the items above before you stop watching the bill."; \
		exit 1; \
	fi
