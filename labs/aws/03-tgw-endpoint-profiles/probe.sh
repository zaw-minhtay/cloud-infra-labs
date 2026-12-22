#!/bin/bash
exec >/dev/console 2>&1
export AWS_MAX_ATTEMPTS=2 AWS_PAGER=""
echo 'BEGIN lab05'
for service in sts logs; do
  host="$service.ap-northeast-1.amazonaws.com"
  echo "$host"
  getent ahostsv4 "$host" | awk '{print $1}' | sort -u
done
aws sts get-caller-identity --region ap-northeast-1 --query Account --output text \
  --cli-connect-timeout 4 --cli-read-timeout 5 || echo 'STS request failed'
echo 'END lab05'
