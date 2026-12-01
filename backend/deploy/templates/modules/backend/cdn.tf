# -----------------------------------------------------------------------------
# Distribucion de CloudFront delante del ALB (solo plantilla springboot-api, modo alb).
#
# Da HTTPS a la API con el certificado por defecto de CloudFront, sin dominio propio.
# CloudFront habla con el ALB por HTTP (el ALB no tiene certificado) y anade la
# cabecera secreta que el listener exige; el ALB solo admite las IP de CloudFront.
# En la plantilla angular-springboot esta funcion la cumple la distribucion del front.
# -----------------------------------------------------------------------------

locals {
  # Politicas gestionadas de CloudFront (IDs fijos publicados por AWS).
  cache_policy_disabled          = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad" # CachingDisabled
  origin_request_all_except_host = "b689b0a8-53d0-40ab-baf2-68738e2966ac" # AllViewerExceptHostHeader
  response_headers_security      = "67f7725c-6f97-4210-82d7-5512b31e9d03" # SecurityHeadersPolicy
}

resource "aws_cloudfront_distribution" "api" {
  count       = var.create_api_distribution && local.via_cloudfront ? 1 : 0
  enabled     = true
  comment     = "${var.name_prefix} API"
  price_class = "PriceClass_100"
  tags        = var.tags

  origin {
    domain_name = aws_lb.app.dns_name
    origin_id   = "alb"

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "http-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }

    custom_header {
      name  = local.origin_header_name
      value = random_password.origin[0].result
    }
  }

  default_cache_behavior {
    target_origin_id = "alb"
    # Una API no debe redirigir (un POST redirigido pierde el cuerpo): solo HTTPS.
    viewer_protocol_policy     = "https-only"
    allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = local.cache_policy_disabled
    origin_request_policy_id   = local.origin_request_all_except_host
    response_headers_policy_id = local.response_headers_security
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }
}
