#!/bin/bash
# Amazon Linux 2023 user data. Run once per new test instance.
exec > /dev/console 2>&1
export AWS_DEFAULT_REGION=ap-northeast-1 AWS_MAX_ATTEMPTS=2 AWS_PAGER=""
echo 'BEGIN VPCE LAB'
ip -4 route show default
ip -6 route show default
for service in sts api.ecr 111122223333.dkr.ecr secretsmanager logs ssm; do
  host="$service.$AWS_DEFAULT_REGION.amazonaws.com"
  echo "$host"
  getent ahostsv4 "$host" | awk '{print $1}' | sort -u
done
if account=$(aws sts get-caller-identity --endpoint-url "https://sts.$AWS_DEFAULT_REGION.amazonaws.com" \
  --query Account --output text --cli-connect-timeout 4 --cli-read-timeout 6); then
  echo "STS caller account $account"
else
  echo 'STS FAILED'
fi
if curl -sSI --max-time 5 https://example.com >/dev/null; then
  echo 'UNEXPECTED public HTTPS reachable'
else
  echo 'Public HTTPS unavailable'
fi
echo 'END VPCE LAB'
