# Makefile for the cluster stack (VPC + EKS + GPU/system node groups).
#
#   make up            - init (remote backend) + apply + install Cluster Autoscaler
#   make autoscaler    - install/upgrade Cluster Autoscaler via Helm
#   make down          - delete k8s-managed AWS resources, THEN terraform destroy
#   make verify-clean  - AWS CLI sweep for orphaned resources that outlive destroy
#   make kubeconfig    - point kubectl at the cluster
#
# Override any of these on the command line, e.g. `make up REGION=us-east-2`.

TERRAFORM        ?= terraform
KUBECTL          ?= kubectl
HELM             ?= helm
AWS              ?= aws
CLUSTER_NAME     ?= gpu-k8s-agent
REGION           ?= us-east-1
BACKEND_CONFIG   ?= backend.hcl
CA_NAMESPACE     ?= kube-system
CA_RELEASE       ?= cluster-autoscaler
CA_CHART         ?= autoscaler/cluster-autoscaler
CA_CHART_VERSION ?= 9.61.0
CA_VALUES        ?= ../../gitops/cluster-autoscaler/values.yaml

.PHONY: up autoscaler down verify-clean kubeconfig

## up: wire the S3 backend, build the cluster, then install the Cluster Autoscaler.
up:
	$(TERRAFORM) init -input=false -backend-config=$(BACKEND_CONFIG)
	$(TERRAFORM) apply -input=false -auto-approve
	$(MAKE) kubeconfig
	$(MAKE) autoscaler

## autoscaler: Helm runs AFTER apply so Terraform stays AWS-only (decision #7).
## Account/region-specific values come from Make vars and terraform output.
autoscaler:
	$(HELM) repo add autoscaler https://kubernetes.github.io/autoscaler --force-update
	$(HELM) repo update autoscaler
	$(HELM) upgrade --install $(CA_RELEASE) $(CA_CHART) \
		--version $(CA_CHART_VERSION) \
		--namespace $(CA_NAMESPACE) --create-namespace \
		--values $(CA_VALUES) \
		--set autoDiscovery.clusterName=$(CLUSTER_NAME) \
		--set awsRegion=$(REGION) \
		--set-string 'rbac.serviceAccount.annotations.eks\.amazonaws\.com/role-arn'=$$($(TERRAFORM) output -raw cluster_autoscaler_role_arn) \
		--wait --timeout 5m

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
	-$(KUBECTL) -n $(CA_NAMESPACE) scale deployment $(CA_RELEASE) --replicas=0 --timeout=30s 2>/dev/null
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
	asgs=$$($(AWS) autoscaling describe-auto-scaling-groups --region $(REGION) \
		--query "AutoScalingGroups[?Tags[?Key=='eks:cluster-name' && Value=='$(CLUSTER_NAME)'] || Tags[?Key=='kubernetes.io/cluster/$(CLUSTER_NAME)' && Value=='owned']].AutoScalingGroupName" \
		--output text 2>/dev/null); \
	if [ -n "$$asgs" ]; then echo "  Auto Scaling groups present: $$asgs"; fail=1; fi; \
	vols=$$($(AWS) ec2 describe-volumes --region $(REGION) \
		--query "Volumes[?State=='available' || Tags[?Key=='kubernetes.io/cluster/$(CLUSTER_NAME)' && (Value=='owned' || Value=='shared')] || Tags[?Key=='ebs.csi.aws.com/cluster' && Value=='true']].[VolumeId,State]" \
		--output text); \
	if [ -n "$$vols" ]; then echo "  EBS volumes present (cluster-tagged, CSI, or unattached - review): $$vols"; fail=1; fi; \
	enis=$$($(AWS) ec2 describe-network-interfaces --region $(REGION) \
		--query "NetworkInterfaces[?Status=='available' || Tags[?Key=='kubernetes.io/cluster/$(CLUSTER_NAME)' && (Value=='owned' || Value=='shared')] || Tags[?Key=='eks:cluster-name' && Value=='$(CLUSTER_NAME)'] || Tags[?Key=='aws:eks:cluster-name' && Value=='$(CLUSTER_NAME)']].[NetworkInterfaceId,Status]" \
		--output text); \
	if [ -n "$$enis" ]; then echo "  ENIs present (cluster-tagged or unattached - review): $$enis"; fail=1; fi; \
	eips=$$($(AWS) ec2 describe-addresses --region $(REGION) \
		--query "Addresses[?AssociationId==null].PublicIp" --output text); \
	if [ -n "$$eips" ]; then echo "  Unassociated Elastic IPs (review): $$eips"; fail=1; fi; \
	albs=$$($(AWS) elbv2 describe-load-balancers --region $(REGION) \
		--query "LoadBalancers[].LoadBalancerName" --output text 2>/dev/null); \
	if [ -n "$$albs" ]; then echo "  ALB/NLB load balancers (review): $$albs"; fail=1; fi; \
	clbs=$$($(AWS) elb describe-load-balancers --region $(REGION) \
		--query "LoadBalancerDescriptions[].LoadBalancerName" --output text 2>/dev/null); \
	if [ -n "$$clbs" ]; then echo "  Classic load balancers (review): $$clbs"; fail=1; fi; \
	roles=$$($(AWS) iam list-roles \
		--query "Roles[?starts_with(RoleName, '$(CLUSTER_NAME)-')].RoleName" --output text 2>/dev/null); \
	if [ -n "$$roles" ]; then echo "  IAM roles present (not billed, but block rebuilds): $$roles"; fail=1; fi; \
	if [ $$fail -eq 0 ]; then \
		echo "CLEAN: no leftover cluster resources found."; \
	else \
		echo "NOT CLEAN: investigate the items above before you stop watching the bill."; \
		exit 1; \
	fi
