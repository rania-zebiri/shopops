#!/bin/bash
# Verifie qu'il ne reste rien de facturable. LECTURE SEULE, ne supprime rien.
export AWS_DEFAULT_REGION=us-east-1
export AWS_PAGER=""
FOUND=0

check() {
  local label="$1"
  local result="$2"
  if [ -z "$result" ] || [ "$result" = "None" ]; then
    echo "OK     $label"
  else
    echo "RESTE  $label : $result"
    FOUND=1
  fi
}

echo "=== Verification de la region $AWS_DEFAULT_REGION ==="

check "Clusters EKS" "$(aws eks list-clusters --query 'clusters' --output text)"
check "Instances EC2 (pending/running/stopped)" "$(aws ec2 describe-instances --filters Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].InstanceId' --output text)"
check "Load balancers classiques" "$(aws elb describe-load-balancers --query 'LoadBalancerDescriptions[].LoadBalancerName' --output text)"
check "Load balancers ALB/NLB" "$(aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName' --output text)"
check "Volumes EBS" "$(aws ec2 describe-volumes --query 'Volumes[].VolumeId' --output text)"
check "NAT Gateways" "$(aws ec2 describe-nat-gateways --filter Name=state,Values=pending,available --query 'NatGateways[].NatGatewayId' --output text)"
check "Adresses IP elastiques" "$(aws ec2 describe-addresses --query 'Addresses[].PublicIp' --output text)"
check "VPC shopops" "$(aws ec2 describe-vpcs --filters Name=tag:Name,Values=shopops-vpc --query 'Vpcs[].VpcId' --output text)"
check "Fonction Lambda shopops" "$(aws lambda list-functions --query "Functions[?starts_with(FunctionName,'shopops')].FunctionName" --output text)"
check "Tables DynamoDB shopops (hors verrou)" "$(aws dynamodb list-tables --query "TableNames[?starts_with(@,'shopops-') && !contains(@,'lock')]" --output text)"
check "Buckets S3 incidents" "$(aws s3api list-buckets --query "Buckets[?starts_with(Name,'shopops-incidents')].Name" --output text)"
check "Depots ECR" "$(aws ecr describe-repositories --query 'repositories[].repositoryName' --output text)"
check "Topics SNS shopops" "$(aws sns list-topics --query "Topics[?contains(TopicArn,'shopops')].TopicArn" --output text)"
check "Alarmes CloudWatch shopops" "$(aws cloudwatch describe-alarms --alarm-name-prefix shopops --query 'MetricAlarms[].AlarmName' --output text)"

echo "==========================================="
if [ "$FOUND" -eq 0 ]; then
  echo "TOUT EST PROPRE : rien de facturable ne tourne."
else
  echo "ATTENTION : des ressources restent. Relance down.sh puis ce script."
  exit 1
fi
