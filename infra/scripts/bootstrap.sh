#!/bin/bash
# Cree UNE FOIS le bucket S3 et la table DynamoDB du backend Terraform. Idempotent.
set -e
export AWS_DEFAULT_REGION=us-east-1
export AWS_PAGER=""
ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
BUCKET="shopops-tfstate-$ACCOUNT"
TABLE="shopops-tf-lock"

if aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
  echo "Bucket $BUCKET existe deja."
else
  aws s3api create-bucket --bucket "$BUCKET" >/dev/null
  echo "Bucket $BUCKET cree."
fi
aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket "$BUCKET" \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

if aws dynamodb describe-table --table-name "$TABLE" >/dev/null 2>&1; then
  echo "Table $TABLE existe deja."
else
  aws dynamodb create-table --table-name "$TABLE" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST >/dev/null
  aws dynamodb wait table-exists --table-name "$TABLE"
  echo "Table $TABLE creee."
fi
echo "Backend pret : bucket=$BUCKET table=$TABLE"
