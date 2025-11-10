#!/bin/bash
set -e

echo "🔹 Validating environment variables..."
: "${AWS_REGION:?Need to set AWS_REGION}"
: "${CLUSTER_NAME:?Need to set CLUSTER_NAME}"

ACCOUNT_ID=$(aws sts get-caller-identity --query "Account" --output text)
OIDC_URL=$(aws eks describe-cluster --name $CLUSTER_NAME --region $AWS_REGION --query "cluster.identity.oidc.issuer" --output text)

echo "🔹 Checking and creating OIDC provider..."
if ! aws iam list-open-id-connect-providers | grep -q "${OIDC_URL#https://}"; then
  eksctl utils associate-iam-oidc-provider --cluster $CLUSTER_NAME --region $AWS_REGION --approve
else
  echo "✅ OIDC provider already exists."
fi

echo "🔹 Creating IAM policy for AWS Load Balancer Controller..."
curl -s -o iam-policy.json https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/main/docs/install/iam_policy.json

if ! aws iam get-policy --policy-arn arn:aws:iam::$ACCOUNT_ID:policy/AWSLoadBalancerControllerIAMPolicy >/dev/null 2>&1; then
  aws iam create-policy \
    --policy-name AWSLoadBalancerControllerIAMPolicy \
    --policy-document file://iam-policy.json
else
  echo "✅ IAM policy already exists."
fi

echo "🔹 Creating IAM ServiceAccount for ALB Controller..."
eksctl create iamserviceaccount \
  --cluster=$CLUSTER_NAME \
  --region=$AWS_REGION \
  --namespace=kube-system \
  --name=aws-load-balancer-controller \
  --attach-policy-arn=arn:aws:iam::$ACCOUNT_ID:policy/AWSLoadBalancerControllerIAMPolicy \
  --approve \
  --override-existing-serviceaccounts

echo "✅ IAM role and OIDC provider ready."

echo "🔹 Ensuring namespaces exist..."
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace cert-manager --dry-run=client -o yaml | kubectl apply -f -
echo "✅ Namespaces ready."
