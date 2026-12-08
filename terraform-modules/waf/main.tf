# Sirve para el ALB (scope REGIONAL) y para CloudFront (scope CLOUDFRONT). Las reglas se evalúan
# por prioridad: geo (1), rate limit de /auth (2), KnownBadInputs (10), SQLi (20) y Common (30).

resource "aws_wafv2_ip_set" "exceptions" {
  name               = "${var.name}-excepciones-geo"
  description        = "IP de salida de VPN corporativas que saltan solo la restriccion geografica"
  scope              = var.scope
  ip_address_version = "IPV4"
  addresses          = var.exception_ips

  tags = var.tags
}

resource "aws_wafv2_web_acl" "this" {
  name        = var.name
  description = "FleetSec: geo, rate limit y reglas administradas"
  scope       = var.scope

  default_action {
    allow {}
  }

  # Bloquea lo que no venga de los países permitidos, salvo las IP de las VPN corporativas.
  rule {
    name     = "geo-restriccion"
    priority = 1

    action {
      block {}
    }

    statement {
      and_statement {
        statement {
          not_statement {
            statement {
              geo_match_statement {
                country_codes = var.allowed_countries
              }
            }
          }
        }

        statement {
          not_statement {
            statement {
              ip_set_reference_statement {
                arn = aws_wafv2_ip_set.exceptions.arn
              }
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name}-geo"
      sampled_requests_enabled   = true
    }
  }

  # Límite de solicitudes por IP en ventanas de 5 minutos, solo en las rutas de autenticación.
  rule {
    name     = "rate-limit-autenticacion"
    priority = 2

    action {
      block {}
    }

    statement {
      rate_based_statement {
        limit                 = var.rate_limit
        evaluation_window_sec = 300
        aggregate_key_type    = "IP"

        scope_down_statement {
          byte_match_statement {
            search_string         = var.auth_path_prefix
            positional_constraint = "STARTS_WITH"

            field_to_match {
              uri_path {}
            }

            text_transformation {
              priority = 0
              type     = "LOWERCASE"
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name}-rate-auth"
      sampled_requests_enabled   = true
    }
  }

  # Entradas maliciosas conocidas, Log4Shell entre ellas.
  rule {
    name     = "AWSManagedRulesKnownBadInputsRuleSet"
    priority = 10

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name}-bad-inputs"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "AWSManagedRulesSQLiRuleSet"
    priority = 20

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesSQLiRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name}-sqli"
      sampled_requests_enabled   = true
    }
  }

  # Todo el grupo bloquea menos las reglas de common_rules_in_count, que quedan en COUNT.
  # El porqué de cada una está en el README.
  rule {
    name     = "AWSManagedRulesCommonRuleSet"
    priority = 30

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"

        dynamic "rule_action_override" {
          for_each = toset(var.common_rules_in_count)

          content {
            name = rule_action_override.value

            action_to_use {
              count {}
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name}-common"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = var.name
    sampled_requests_enabled   = true
  }

  tags = var.tags
}

# AWS exige que el log group del WAF empiece por aws-waf-logs-. El header Authorization no se guarda.
resource "aws_cloudwatch_log_group" "waf" {
  name              = "aws-waf-logs-${var.name}"
  retention_in_days = 365
  kms_key_id        = var.log_kms_key_arn

  tags = var.tags
}

resource "aws_wafv2_web_acl_logging_configuration" "this" {
  resource_arn            = aws_wafv2_web_acl.this.arn
  log_destination_configs = [aws_cloudwatch_log_group.waf.arn]

  redacted_fields {
    single_header {
      name = "authorization"
    }
  }
}

# Solo aplica con scope REGIONAL. Con CloudFront la ACL se asocia desde la distribución.
resource "aws_wafv2_web_acl_association" "this" {
  count = length(var.associate_resource_arns)

  resource_arn = var.associate_resource_arns[count.index]
  web_acl_arn  = aws_wafv2_web_acl.this.arn
}
