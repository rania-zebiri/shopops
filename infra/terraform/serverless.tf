data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "incidents" {
  bucket        = "shopops-incidents-${data.aws_caller_identity.current.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "incidents" {
  bucket                  = aws_s3_bucket.incidents.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_sns_topic" "alerts" {
  name = "shopops-alerts"
}

data "archive_file" "lambda" {
  type        = "zip"
  source_file = "${path.module}/../lambda/handler.py"
  output_path = "${path.module}/lambda.zip"
}

resource "aws_lambda_function" "remediation" {
  function_name    = "shopops-remediation"
  role             = data.aws_iam_role.lab_role.arn
  runtime          = "python3.12"
  handler          = "handler.lambda_handler"
  filename         = data.archive_file.lambda.output_path
  source_code_hash = data.archive_file.lambda.output_base64sha256
  timeout          = 30

  environment {
    variables = {
      TABLE_NAME  = aws_dynamodb_table.incidents.name
      BUCKET_NAME = aws_s3_bucket.incidents.bucket
    }
  }
}

resource "aws_lambda_permission" "sns" {
  statement_id  = "AllowSNSInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.remediation.function_name
  principal     = "sns.amazonaws.com"
  source_arn    = aws_sns_topic.alerts.arn
}

resource "aws_sns_topic_subscription" "lambda" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "lambda"
  endpoint  = aws_lambda_function.remediation.arn
}

resource "aws_cloudwatch_metric_alarm" "node_cpu" {
  alarm_name          = "shopops-node-cpu-high"
  alarm_description   = "CPU moyen des noeuds EKS superieur a 75 pour cent"
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 1
  threshold           = 75
  comparison_operator = "GreaterThanThreshold"

  dimensions = {
    AutoScalingGroupName = aws_eks_node_group.workers.resources[0].autoscaling_groups[0].name
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
}
