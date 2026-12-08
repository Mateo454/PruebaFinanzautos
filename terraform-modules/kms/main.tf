# La key policy no usa Principal "*". La cuenta administra la llave con arn:...:root, que delega en IAM.
# Los servicios de AWS que escriben directo (CloudTrail, Config, Flow Logs) entran con su principal
# de servicio, limitado a esta cuenta.

locals {
  root_arn = "arn:aws:iam::${var.account_id}:root"
  usage_actions = [
    "kms:Encrypt",
    "kms:Decrypt",
    "kms:ReEncrypt*",
    "kms:GenerateDataKey*",
    "kms:DescribeKey",
  ]
}

data "aws_iam_policy_document" "key" {
  #checkov:skip=CKV_AWS_109:En una key policy Resource "*" es la propia llave y la cuenta tiene que poder administrarla. No hay Principal "*".
  #checkov:skip=CKV_AWS_111:En una key policy Resource "*" se refiere solo a esta llave.
  #checkov:skip=CKV_AWS_356:En una key policy Resource "*" se refiere solo a esta llave.
  for_each = var.keys

  statement {
    sid       = "AdministracionDeLaCuenta"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = [local.root_arn]
    }
  }

  dynamic "statement" {
    for_each = length(each.value.service_principals) > 0 ? [1] : []

    content {
      sid       = "UsoPorServiciosDeAWS"
      actions   = local.usage_actions
      resources = ["*"]

      principals {
        type        = "Service"
        identifiers = each.value.service_principals
      }

      condition {
        test     = "StringEquals"
        variable = "aws:SourceAccount"
        values   = [var.account_id]
      }
    }
  }

  dynamic "statement" {
    for_each = each.value.cloudwatch_logs ? [1] : []

    content {
      sid       = "UsoPorCloudWatchLogs"
      actions   = local.usage_actions
      resources = ["*"]

      principals {
        type        = "Service"
        identifiers = ["logs.${var.region}.amazonaws.com"]
      }

      condition {
        test     = "ArnLike"
        variable = "kms:EncryptionContext:aws:logs:arn"
        values   = ["arn:aws:logs:${var.region}:${var.account_id}:*"]
      }
    }
  }
}

resource "aws_kms_key" "this" {
  for_each = var.keys

  description             = each.value.description
  enable_key_rotation     = true
  rotation_period_in_days = 365
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.key[each.key].json

  tags = merge(var.tags, { Name = "${var.name_prefix}-${each.key}" })
}

resource "aws_kms_alias" "this" {
  for_each = var.keys

  name          = "alias/${var.name_prefix}-${each.key}"
  target_key_id = aws_kms_key.this[each.key].key_id
}
