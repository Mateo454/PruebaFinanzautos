locals {
  alarm_filters = {
    "uso-de-root" = {
      description = "Login o uso de la cuenta root (CIS 1.7 / 4.3)"
      pattern     = "{ $.userIdentity.type = \"Root\" && $.userIdentity.invokedBy NOT EXISTS && $.eventType != \"AwsServiceEvent\" }"
    }
    "cambios-iam" = {
      description = "Cambios en politicas de IAM (CIS 4.4)"
      pattern     = "{ ($.eventName=DeleteGroupPolicy) || ($.eventName=DeleteRolePolicy) || ($.eventName=DeleteUserPolicy) || ($.eventName=PutGroupPolicy) || ($.eventName=PutRolePolicy) || ($.eventName=PutUserPolicy) || ($.eventName=CreatePolicy) || ($.eventName=DeletePolicy) || ($.eventName=CreatePolicyVersion) || ($.eventName=DeletePolicyVersion) || ($.eventName=AttachRolePolicy) || ($.eventName=DetachRolePolicy) || ($.eventName=AttachUserPolicy) || ($.eventName=DetachUserPolicy) || ($.eventName=AttachGroupPolicy) || ($.eventName=DetachGroupPolicy) }"
    }
    "cambios-security-groups" = {
      description = "Cambios en security groups (CIS 4.10)"
      pattern     = "{ ($.eventName=AuthorizeSecurityGroupIngress) || ($.eventName=AuthorizeSecurityGroupEgress) || ($.eventName=RevokeSecurityGroupIngress) || ($.eventName=RevokeSecurityGroupEgress) || ($.eventName=CreateSecurityGroup) || ($.eventName=DeleteSecurityGroup) }"
    }
    "desactivar-rotacion-kms" = {
      description = "DisableKeyRotation, DisableKey o ScheduleKeyDeletion sobre una CMK (CIS 4.7)"
      pattern     = "{ ($.eventSource = kms.amazonaws.com) && (($.eventName=DisableKeyRotation) || ($.eventName=DisableKey) || ($.eventName=ScheduleKeyDeletion)) }"
    }
  }

  config_rules = {
    "cloudtrail-enabled"               = { source = "CLOUD_TRAIL_ENABLED", params = {} }
    "encrypted-volumes"                = { source = "ENCRYPTED_VOLUMES", params = {} }
    "guardduty-enabled-centralized"    = { source = "GUARDDUTY_ENABLED_CENTRALIZED", params = {} }
    "s3-bucket-public-read-prohibited" = { source = "S3_BUCKET_PUBLIC_READ_PROHIBITED", params = {} }
    "root-account-mfa-enabled"         = { source = "ROOT_ACCOUNT_MFA_ENABLED", params = {} }
    "iam-root-access-key-check"        = { source = "IAM_ROOT_ACCESS_KEY_CHECK", params = {} }
    "iam-password-policy" = {
      source = "IAM_PASSWORD_POLICY"
      params = {
        RequireUppercaseCharacters = "true"
        RequireLowercaseCharacters = "true"
        RequireSymbols             = "true"
        RequireNumbers             = "true"
        MinimumPasswordLength      = "14"
        PasswordReusePrevention    = "24"
        MaxPasswordAge             = "90"
      }
    }
  }

  guardduty_features = ["S3_DATA_EVENTS", "EBS_MALWARE_PROTECTION", "RDS_LOGIN_EVENTS"]
  region_features = flatten([
    for r in var.guardduty_regions : [
      for f in local.guardduty_features : { region = r, feature = f }
    ]
  ])
}

# Alertas por SNS

resource "aws_sns_topic" "alerts" {
  name              = "${var.name_prefix}-alertas-seguridad"
  kms_master_key_id = var.logs_kms_key_arn

  tags = var.tags
}

data "aws_iam_policy_document" "alerts" {
  statement {
    sid       = "PublicarDesdeEventBridgeYCloudWatch"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts.arn]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com", "cloudwatch.amazonaws.com", "cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "alerts" {
  arn    = aws_sns_topic.alerts.arn
  policy = data.aws_iam_policy_document.alerts.json
}

resource "aws_sns_topic_subscription" "email" {
  for_each = toset(var.alert_emails)

  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = each.value
}

# CloudTrail

resource "aws_cloudwatch_log_group" "trail" {
  name              = "/cloudtrail/${var.name_prefix}"
  retention_in_days = 365
  kms_key_id        = var.logs_kms_key_arn

  tags = var.tags
}

data "aws_iam_policy_document" "trail_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "trail_write" {
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.trail.arn}:*"]
  }
}

resource "aws_iam_role" "trail" {
  name               = "${var.name_prefix}-cloudtrail-logs"
  assume_role_policy = data.aws_iam_policy_document.trail_assume.json

  tags = var.tags
}

resource "aws_iam_role_policy" "trail" {
  name   = "escribir-en-cloudwatch"
  role   = aws_iam_role.trail.id
  policy = data.aws_iam_policy_document.trail_write.json
}

resource "aws_cloudtrail" "this" {
  name                          = "${var.name_prefix}-trail"
  s3_bucket_name                = var.logs_bucket_id
  s3_key_prefix                 = "cloudtrail"
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true
  kms_key_id                    = var.logs_kms_key_arn
  cloud_watch_logs_group_arn    = "${aws_cloudwatch_log_group.trail.arn}:*"
  cloud_watch_logs_role_arn     = aws_iam_role.trail.arn
  sns_topic_name                = aws_sns_topic.alerts.name

  event_selector {
    read_write_type           = "All"
    include_management_events = true

    data_resource {
      type   = "AWS::S3::Object"
      values = ["${var.data_bucket_arn}/"]
    }
  }

  tags = var.tags

  depends_on = [aws_iam_role_policy.trail]
}

# Alarmas CIS 4.x sobre el log group del trail.
resource "aws_cloudwatch_log_metric_filter" "this" {
  for_each = local.alarm_filters

  name           = "${var.name_prefix}-${each.key}"
  log_group_name = aws_cloudwatch_log_group.trail.name
  pattern        = each.value.pattern

  metric_transformation {
    name      = each.key
    namespace = "${var.name_prefix}/CISAlarmas"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "this" {
  for_each = local.alarm_filters

  alarm_name          = "${var.name_prefix}-${each.key}"
  alarm_description   = each.value.description
  namespace           = "${var.name_prefix}/CISAlarmas"
  metric_name         = each.key
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  tags = var.tags

  depends_on = [aws_cloudwatch_log_metric_filter.this]
}

# AWS Config

data "aws_iam_policy_document" "config_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["config.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "config_delivery" {
  statement {
    actions   = ["s3:GetBucketAcl"]
    resources = [var.logs_bucket_arn]
  }

  statement {
    actions   = ["s3:PutObject"]
    resources = ["${var.logs_bucket_arn}/config/AWSLogs/${var.account_id}/Config/*"]
  }

  statement {
    actions   = ["kms:GenerateDataKey", "kms:Decrypt"]
    resources = [var.logs_kms_key_arn]
  }
}

resource "aws_iam_role" "config" {
  name               = "${var.name_prefix}-config"
  assume_role_policy = data.aws_iam_policy_document.config_assume.json

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "config" {
  role       = aws_iam_role.config.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWS_ConfigRole"
}

resource "aws_iam_role_policy" "config_delivery" {
  name   = "entregar-en-bucket-de-logs"
  role   = aws_iam_role.config.id
  policy = data.aws_iam_policy_document.config_delivery.json
}

resource "aws_config_configuration_recorder" "this" {
  name     = "${var.name_prefix}-recorder"
  role_arn = aws_iam_role.config.arn

  recording_group {
    all_supported                 = true
    include_global_resource_types = true
  }
}

resource "aws_config_delivery_channel" "this" {
  name           = "${var.name_prefix}-channel"
  s3_bucket_name = var.logs_bucket_id
  s3_key_prefix  = "config"
  s3_kms_key_arn = var.logs_kms_key_arn

  depends_on = [aws_config_configuration_recorder.this]
}

resource "aws_config_configuration_recorder_status" "this" {
  name       = aws_config_configuration_recorder.this.name
  is_enabled = true

  depends_on = [aws_config_delivery_channel.this]
}

resource "aws_config_config_rule" "this" {
  for_each = local.config_rules

  name = "${var.name_prefix}-${each.key}"

  source {
    owner             = "AWS"
    source_identifier = each.value.source
  }

  input_parameters = length(each.value.params) > 0 ? jsonencode(each.value.params) : null

  depends_on = [aws_config_configuration_recorder_status.this]
}

# GuardDuty, un detector por región de var.guardduty_regions

resource "aws_guardduty_detector" "this" {
  #checkov:skip=CKV2_AWS_3:Es una cuenta independiente, sin AWS Organizations. El detector se crea region por region.
  for_each = toset(var.guardduty_regions)

  region                       = each.key
  enable                       = true
  finding_publishing_frequency = "FIFTEEN_MINUTES"

  tags = var.tags
}

# S3 Protection (S3_DATA_EVENTS), Malware Protection (EBS) y eventos de login de RDS.
resource "aws_guardduty_detector_feature" "this" {
  for_each = { for p in local.region_features : "${p.region}/${p.feature}" => p }

  region      = each.value.region
  detector_id = aws_guardduty_detector.this[each.value.region].id
  name        = each.value.feature
  status      = "ENABLED"
}

# Solo llegan al SNS los hallazgos HIGH y CRITICAL (severidad 7 o más) de la región principal.
resource "aws_cloudwatch_event_rule" "guardduty_high" {
  name        = "${var.name_prefix}-guardduty-high"
  description = "Hallazgos de GuardDuty con severidad HIGH o superior"

  event_pattern = jsonencode({
    source        = ["aws.guardduty"]
    "detail-type" = ["GuardDuty Finding"]
    detail        = { severity = [{ numeric = [">=", 7] }] }
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_target" "guardduty_high" {
  rule = aws_cloudwatch_event_rule.guardduty_high.name
  arn  = aws_sns_topic.alerts.arn
}

# Security Hub

resource "aws_securityhub_account" "this" {
  enable_default_standards  = false
  auto_enable_controls      = true
  control_finding_generator = "SECURITY_CONTROL"

  depends_on = [aws_config_configuration_recorder_status.this]
}

resource "aws_securityhub_standards_subscription" "fsbp" {
  standards_arn = "arn:aws:securityhub:${var.region}::standards/aws-foundational-security-best-practices/v/1.0.0"

  depends_on = [aws_securityhub_account.this]
}

resource "aws_securityhub_standards_subscription" "cis" {
  standards_arn = "arn:aws:securityhub:::ruleset/cis-aws-foundations-benchmark/v/1.4.0"

  depends_on = [aws_securityhub_account.this]
}
