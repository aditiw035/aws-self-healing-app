# The only action the system is allowed to run
resource "aws_ssm_document" "rollback" {
  name          = "selfheal-rollback"
  document_type = "Command"
  content = jsonencode({
    schemaVersion = "2.2"
    description   = "Roll back the web deployment"
    mainSteps = [{
      action = "aws:runShellScript"
      name   = "rollback"
      inputs = {
        runCommand = [
          "/usr/local/bin/k3s kubectl rollout undo deployment/web",
          "/usr/local/bin/k3s kubectl rollout status deployment/web --timeout=120s"
        ]
      }
    }]
  })
}

data "archive_file" "healer" {
  type        = "zip"
  output_path = "${path.module}/healer.zip"

  source {
    filename = "index.py"
    content  = file("${path.module}/healer.py")
  }
}

resource "aws_iam_role" "healer" {
  name = "selfheal-lambda"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "healer_logs" {
  role       = aws_iam_role.healer.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "healer_ssm" {
  name = "run-rollback-only"
  role = aws_iam_role.healer.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "ssm:SendCommand"
      Resource = [aws_ssm_document.rollback.arn, aws_ssm_document.diagnose.arn, aws_instance.k3s.arn]
    }]
  })
}

resource "aws_lambda_function" "healer" {
  function_name    = "selfheal-healer"
  role             = aws_iam_role.healer.arn
  runtime          = "python3.13"
  handler          = "index.handler"
  filename         = data.archive_file.healer.output_path
  source_code_hash = data.archive_file.healer.output_base64sha256
  timeout          = 180

  environment {
    variables = merge({
      INSTANCE_ID = aws_instance.k3s.id
      DOCUMENT    = aws_ssm_document.rollback.name
      DIAGNOSE    = aws_ssm_document.diagnose.name
    }, var.alert_email == "" ? {} : { TOPIC = aws_sns_topic.alerts[0].arn })
  }
}

resource "aws_cloudwatch_event_rule" "alarm" {
  name = "selfheal-alarm"
  event_pattern = jsonencode({
    source      = ["aws.cloudwatch"]
    detail-type = ["CloudWatch Alarm State Change"]
    detail = {
      alarmName = [aws_cloudwatch_metric_alarm.bad_pods.alarm_name]
      state     = { value = ["ALARM"] }
    }
  })
}

resource "aws_cloudwatch_event_target" "healer" {
  rule = aws_cloudwatch_event_rule.alarm.name
  arn  = aws_lambda_function.healer.arn
}

resource "aws_lambda_permission" "events" {
  statement_id  = "AllowEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.healer.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.alarm.arn
}

# Email reports: put your email in "default" to turn them on
variable "alert_email" {
  default = ""
}

resource "aws_sns_topic" "alerts" {
  count = var.alert_email == "" ? 0 : 1
  name  = "selfheal-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.alerts[0].arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_iam_role_policy" "healer_sns" {
  count = var.alert_email == "" ? 0 : 1
  name  = "publish-alerts"
  role  = aws_iam_role.healer.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "sns:Publish"
      Resource = aws_sns_topic.alerts[0].arn
    }]
  })
}
