#!/bin/bash
set -euo pipefail

# Money Balancer - AWS Deployment Script
# Deploys the app using CloudFormation on a single EC2 instance

STACK_NAME="money-balancer"
REGION="${AWS_DEFAULT_REGION:-us-east-1}"
INSTANCE_TYPE="${INSTANCE_TYPE:-t3.micro}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE="$SCRIPT_DIR/cloudformation.yml"

echo "=== Money Balancer AWS Deployment ==="
echo ""

# Check prerequisites
for cmd in aws; do
    if ! command -v "$cmd" &> /dev/null; then
        echo "Error: '$cmd' is required but not installed."
        echo "Install the AWS CLI: https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html"
        exit 1
    fi
done

# Verify AWS credentials
if ! aws sts get-caller-identity &> /dev/null; then
    echo "Error: AWS credentials not configured."
    echo "Run 'aws configure' to set up your credentials."
    exit 1
fi

echo "AWS Account: $(aws sts get-caller-identity --query Account --output text)"
echo "Region: $REGION"
echo ""

# Get or create key pair
echo "--- SSH Key Pair ---"
EXISTING_KEYS=$(aws ec2 describe-key-pairs --region "$REGION" --query 'KeyPairs[*].KeyName' --output text 2>/dev/null || echo "")

if [ -z "$EXISTING_KEYS" ]; then
    echo "No existing key pairs found. Creating one..."
    KEY_NAME="money-balancer-key"
    aws ec2 create-key-pair \
        --key-name "$KEY_NAME" \
        --region "$REGION" \
        --query 'KeyMaterial' \
        --output text > "$KEY_NAME.pem"
    chmod 400 "$KEY_NAME.pem"
    echo "Created key pair '$KEY_NAME' and saved private key to $KEY_NAME.pem"
    echo "IMPORTANT: Keep this file safe - you need it to SSH into your server!"
else
    echo "Available key pairs:"
    echo "$EXISTING_KEYS" | tr '\t' '\n' | nl
    echo ""
    read -rp "Enter key pair name to use: " KEY_NAME
    if [ -z "$KEY_NAME" ]; then
        echo "Error: Key pair name is required."
        exit 1
    fi
fi

echo ""

# Generate JWT secret
JWT_SECRET=$(openssl rand -hex 32 2>/dev/null || cat /dev/urandom | tr -dc 'a-zA-Z0-9' | fold -w 64 | head -n 1)

# Deploy CloudFormation stack
echo "--- Deploying Stack ---"
echo "Stack name: $STACK_NAME"
echo "Instance type: $INSTANCE_TYPE"
echo "Template: $TEMPLATE"
echo ""

aws cloudformation deploy \
    --template-file "$TEMPLATE" \
    --stack-name "$STACK_NAME" \
    --region "$REGION" \
    --parameter-overrides \
        InstanceType="$INSTANCE_TYPE" \
        KeyPairName="$KEY_NAME" \
        JwtSecret="$JWT_SECRET" \
    --capabilities CAPABILITY_IAM \
    --no-fail-on-empty-changeset

echo ""
echo "--- Deployment Complete ---"
echo ""

# Get outputs
PUBLIC_IP=$(aws cloudformation describe-stacks \
    --stack-name "$STACK_NAME" \
    --region "$REGION" \
    --query 'Stacks[0].Outputs[?OutputKey==`PublicIP`].OutputValue' \
    --output text)

echo "============================================"
echo "  Money Balancer is deploying!"
echo "============================================"
echo ""
echo "  URL:  http://$PUBLIC_IP"
echo "  SSH:  ssh -i $KEY_NAME.pem ec2-user@$PUBLIC_IP"
echo ""
echo "  The app may take 2-3 minutes to start up"
echo "  as it pulls the Docker image."
echo ""
echo "  Share the URL with your friends!"
echo "============================================"
echo ""
echo "Useful commands:"
echo "  Check status:    ssh -i $KEY_NAME.pem ec2-user@$PUBLIC_IP 'docker ps'"
echo "  View logs:       ssh -i $KEY_NAME.pem ec2-user@$PUBLIC_IP 'cd /opt/money-balancer && docker compose logs -f'"
echo "  Tear down:       aws cloudformation delete-stack --stack-name $STACK_NAME --region $REGION"
