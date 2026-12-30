$ cat /usr/local/bin/badpods.sh
#!/bin/sh
TOKEN=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
REGION=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/region)
COUNT=$(/usr/local/bin/k3s kubectl get pods --no-headers | grep -cE 'ErrImagePull|ImagePullBackOff|CrashLoopBackOff')
/snap/bin/aws cloudwatch put-metric-data --namespace SelfHeal --metric-name BadPods --value "$COUNT" --region "$REGION"
