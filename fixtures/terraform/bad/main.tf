# Deliberately badly formatted and invalid: the self-test proves terraform-checks blocks it.
terraform {
required_version = ">= 1.9"
}
variable "unused" {}
output "x" { value = var.does_not_exist }
