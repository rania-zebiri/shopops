#!/bin/bash
# CREE toute l'infrastructure et deploie l'application. A utiliser avec down.sh.
set -e
export AWS_DEFAULT_REGION=us-east-1
export AWS_PAGER=""
CLUSTER="eks-shopops"
DIR="$(cd "$(dirname "$0")" && pwd)"
TF_DIR="$DIR/../terraform"
K8S_DIR="$DIR/../k8s"

echo "=== 1/5 Terraform apply ==="
ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
aws s3api head-bucket --bucket "shopops-incidents-$ACCOUNT" 2>/dev/null || aws s3api create-bucket --bucket "shopops-incidents-$ACCOUNT" >/dev/null
MY_IP="$(curl -s https://checkip.amazonaws.com | tr -d '[:space:]')"
echo "Ton IP publique (SSH autorise uniquement pour elle) : $MY_IP"
cd "$TF_DIR"
terraform init
terraform apply -auto-approve -var "admin_cidr=$MY_IP/32"

echo "=== 2/5 Configuration de kubectl ==="
aws eks update-kubeconfig --name "$CLUSTER"

echo "=== 3/5 Deploiement de l'application (namespace retail) ==="
kubectl apply -f "$K8S_DIR/gp3-storageclass.yaml"
kubectl apply -k "$K8S_DIR"
kubectl wait --for=condition=available deployments --all -n retail --timeout=600s
kubectl apply -f "$K8S_DIR/jenkins-rbac.yaml"
kubectl apply -f "$K8S_DIR/hpa-ui.yaml"

echo "=== 4/5 Prometheus et Grafana ==="
GRAFANA_PASSWORD="${GRAFANA_PASSWORD:-$(openssl rand -base64 12)}"
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null
helm repo update >/dev/null
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace \
  -f "$K8S_DIR/monitoring-values.yaml" \
  --set grafana.adminPassword="$GRAFANA_PASSWORD" \
  --wait --timeout 10m

echo "=== 5/5 Adresses utiles ==="
kubectl apply -f "$K8S_DIR/monitoring-alert-rule.yaml"
echo "Site (peut mettre 2-3 min a repondre) : http://$(kubectl get svc ui -n retail -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
echo "Jenkins : $(terraform output -raw jenkins_url)"
echo "Grafana : lance  kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80  puis ouvre http://localhost:3000"
echo "Grafana utilisateur : admin   mot de passe : $GRAFANA_PASSWORD"
echo ""
echo "RAPPEL : avant toute pause, lance infra/scripts/down.sh"
