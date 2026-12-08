# CloudFront delante del ALB, sin caché porque sirve una API. Reenvía todo y el WAF filtra en el borde.
# Hay que llamarlo con el provider de us-east-1.

resource "aws_cloudfront_response_headers_policy" "security" {
  name = "${var.name_prefix}-headers-seguridad"

  security_headers_config {
    strict_transport_security {
      access_control_max_age_sec = 31536000
      include_subdomains         = true
      preload                    = true
      override                   = true
    }

    content_type_options {
      override = true
    }

    frame_options {
      frame_option = "DENY"
      override     = true
    }

    referrer_policy {
      referrer_policy = "strict-origin-when-cross-origin"
      override        = true
    }
  }
}

resource "aws_cloudfront_distribution" "this" {
  #checkov:skip=CKV_AWS_86:Los logs estandar de CloudFront necesitan ACL en el bucket. El trafico ya queda en los logs del WAF y del ALB.
  #checkov:skip=CKV_AWS_310:No hay origen secundario porque el ALB ya es multi-AZ.
  #checkov:skip=CKV_AWS_374:La restriccion geografica la hace el WAF, que admite excepciones para las VPN.
  #checkov:skip=CKV_AWS_305:Es una API sin documento raiz. El origen responde "/".
  #checkov:skip=CKV2_AWS_47:La ACL llega por variable desde el modulo waf, que ya bloquea con AWSManagedRulesKnownBadInputsRuleSet.
  enabled         = true
  is_ipv6_enabled = true
  comment         = "${var.name_prefix} - borde con WAF"
  aliases         = var.aliases
  web_acl_id      = var.web_acl_arn
  price_class     = "PriceClass_100"

  origin {
    domain_name = var.origin_domain_name
    origin_id   = "alb"

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  default_cache_behavior {
    target_origin_id       = "alb"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true

    # IDs de las políticas administradas Managed-CachingDisabled y Managed-AllViewer.
    cache_policy_id            = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
    origin_request_policy_id   = "216adef6-5c7f-47e4-b989-5492eafa07d3"
    response_headers_policy_id = aws_cloudfront_response_headers_policy.security.id
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = var.acm_certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  tags = var.tags
}
