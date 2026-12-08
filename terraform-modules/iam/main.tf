# Terraform no puede gestionar las claves de acceso de root. Las vigilan la regla de Config
# iam-root-access-key-check y la alarma de uso de root del módulo monitoring.

resource "aws_iam_account_password_policy" "this" {
  minimum_password_length        = 14
  require_lowercase_characters   = true
  require_uppercase_characters   = true
  require_numbers                = true
  require_symbols                = true
  allow_users_to_change_password = true
  max_password_age               = 90
  password_reuse_prevention      = 24
}

data "aws_iam_policy_document" "ecs_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_id]
    }
  }
}

# Rol de ejecución, uno por servicio. ECS lo usa para bajar la imagen, escribir logs e inyectar el secreto.

data "aws_iam_policy_document" "execution" {
  for_each = var.services

  statement {
    sid       = "EscribirLogsDelServicio"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:${var.region}:${var.account_id}:log-group:${var.log_group_prefix}-${each.key}:*"]
  }

  statement {
    sid = "TokenDeECR"
    # ecr:GetAuthorizationToken no acepta otro recurso que "*". Es la única acción con comodín.
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  dynamic "statement" {
    for_each = length(each.value.ecr_repository_arns) > 0 ? [1] : []

    content {
      sid       = "BajarImagenesDelServicio"
      actions   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability"]
      resources = each.value.ecr_repository_arns
    }
  }

  dynamic "statement" {
    for_each = length(each.value.secret_arns) > 0 ? [1] : []

    content {
      sid       = "LeerSecretosDelServicio"
      actions   = ["secretsmanager:GetSecretValue"]
      resources = each.value.secret_arns
    }
  }

  dynamic "statement" {
    for_each = length(each.value.secret_kms_key_arns) > 0 ? [1] : []

    content {
      sid       = "DescifrarSecretosDelServicio"
      actions   = ["kms:Decrypt"]
      resources = each.value.secret_kms_key_arns
    }
  }
}

resource "aws_iam_role" "execution" {
  for_each = var.services

  name               = "${var.name_prefix}-${each.key}-exec"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json

  tags = var.tags
}

resource "aws_iam_role_policy" "execution" {
  #checkov:skip=CKV_AWS_355:ecr:GetAuthorizationToken solo acepta Resource "*". Las demas acciones usan ARN concretos.
  #checkov:skip=CKV_AWS_290:La unica accion sin recurso concreto es ecr:GetAuthorizationToken, que no admite otro.
  for_each = var.services

  name   = "ejecucion-minima"
  role   = aws_iam_role.execution[each.key].id
  policy = data.aws_iam_policy_document.execution[each.key].json
}

# Rol de tarea, uno por servicio. Lo usa el código de la aplicación y solo da acceso a lo que
# el servicio necesita de S3.

locals {
  services_with_s3 = { for k, v in var.services : k => v if length(v.s3_object_arns) > 0 }
}

data "aws_iam_policy_document" "task" {
  for_each = local.services_with_s3

  statement {
    sid       = "ObjetosDelServicio"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = each.value.s3_object_arns
  }

  dynamic "statement" {
    for_each = length(each.value.s3_kms_key_arns) > 0 ? [1] : []

    content {
      sid       = "CifradoDelBucket"
      actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
      resources = each.value.s3_kms_key_arns
    }
  }
}

resource "aws_iam_role" "task" {
  for_each = var.services

  name               = "${var.name_prefix}-${each.key}-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json

  tags = var.tags
}

resource "aws_iam_role_policy" "task" {
  for_each = local.services_with_s3

  name   = "acceso-minimo-s3"
  role   = aws_iam_role.task[each.key].id
  policy = data.aws_iam_policy_document.task[each.key].json
}
