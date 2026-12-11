output "alb_dns_name" {
  description = "DNS name of the Application Load Balancer"
  value       = aws_lb.main_alb.dns_name
}

output "alb_url" {
  description = "Application URL"
  value       = "http://${aws_lb.main_alb.dns_name}"
}
