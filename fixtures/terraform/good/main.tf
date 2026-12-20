# Minimal clean root: the self-test proves terraform-checks passes good code.
terraform {
  required_version = ">= 1.9"
}

output "greeting" {
  description = "Static value, no providers needed."
  value       = "hello"
}
