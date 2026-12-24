variable "domain_name" {
  description = ""
  type        = string
}

variable "subject_alternative_names" {
  description = ""
  type        = list(string)
  default     = []
}

variable "zone_id" {
  description = ""
  type        = string
}

variable "key_algorithm" {
  description = "Key algorithm of the certificate ACM issues"
  type        = string
  default     = "EC_secp384r1"
}
