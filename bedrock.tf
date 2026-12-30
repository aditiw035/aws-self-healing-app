# Read-only: collect what the AI needs to see
resource "aws_ssm_document" "diagnose" {
  name          = "selfheal-diagnose"
  document_type = "Command"
  content = jsonencode({
    schemaVersion = "2.2"
    description   = "Collect pod status and recent events"
    mainSteps = [{
      action = "aws:runShellScript"
      name   = "diagnose"
      inputs = {
        runCommand = [
          "/usr/local/bin/k3s kubectl get pods",
          "/usr/local/bin/k3s kubectl get events --sort-by=.lastTimestamp | tail -n 15"
        ]
      }
    }]
  })
}

resource "aws_iam_role_policy" "healer_ai" {
  name = "bedrock-and-results"
  role = aws_iam_role.healer.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "bedrock:InvokeModel"
        Resource = [
          "arn:aws:bedrock:*:*:inference-profile/apac.amazon.nova-micro-v1:0",
          "arn:aws:bedrock:*::foundation-model/amazon.nova-micro-v1:0"
        ]
      },
      {
        Effect   = "Allow"
        Action   = "ssm:GetCommandInvocation"
        Resource = "*"
      }
    ]
  })
}
