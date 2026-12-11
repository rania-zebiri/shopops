#!/bin/bash
# DETRUIT tout ce qui est facturable. A lancer avant chaque pause.
export AWS_DEFAULT_REGION=us-east-1
export AWS_PAGER=""
CLUSTER="eks-shopops"
DIR="$(cd "$(dirname "$0")" && pwd)"
TF_DIR="$DIR/../terraform"

# wait_empty "libelle" commande... : attend que la commande ne renvoie plus rien (max 5 min)
wait_empty() {
  local label="$1"
  shift
  for i in $(seq 1 30); do
    out="$("$@" 2>/dev/null)"
    if [ -z "$out" ] || [ "$out" = "None" ]; then
      echo "  -> $label : supprime"
      return 0
    fi
    echo "  ... attente : $label ($i/30)"
    sleep 10
  done
  echo "  !! $label encore present apres 5 minutes"
  return 1
}

echo "=== 1/3 Nettoyage cote Kubernetes ==="
if aws eks describe-cluster --name "$CLUSTER" >/dev/null 2>&1; then
  aws eks update-kubeconfig --name "$CLUSTER" >/dev/null
  kubectl delete svc --all -n retail --ignore-not-found || true
  helm uninstall monitoring -n monitoring || true
  kubectl delete pvc --all -n monitoring --ignore-not-found || true
  wait_empty "load balancers classiques" aws elb describe-load-balancers --query 'LoadBalancerDescriptions[].LoadBalancerName' --output text
  wait_empty "load balancers ALB/NLB" aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName' --output text
  wait_empty "volumes EBS Kubernetes" aws ec2 describe-volumes --filters Name=tag-key,Values=kubernetes.io/created-for/pvc/name --query 'Volumes[].VolumeId' --output text
else
  echo "Cluster $CLUSTER absent : etape Kubernetes ignoree."
fi

echo "=== 2/3 terraform destroy ==="
ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
aws s3 rb "s3://shopops-incidents-$ACCOUNT" --force 2>/dev/null || true
cd "$TF_DIR" || exit 1
terraform destroy -auto-approve -var 'admin_cidr=0.0.0.0/0'

echo "=== 3/3 Verification ==="
"$DIR/verify-clean.sh"
