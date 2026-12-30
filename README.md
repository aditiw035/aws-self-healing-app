# Self-healing app on AWS with an AI incident responder
k3s → CloudWatch → EventBridge → Lambda → Bedrock → Systems Manager → SNS

Working: automatic rollback of a bad deployment.
Planned: out-of-memory fix, traffic spike scaling, dashboard.
