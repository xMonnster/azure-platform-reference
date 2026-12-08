variable "name" {
  description = "Purpose suffix, e.g. plan or apply-dev."
  type        = string
}

variable "github_owner" {
  type = string
}

variable "repository" {
  type = string
}

variable "subjects" {
  description = "OIDC subject suffixes, e.g. [\"environment:dev\", \"pull_request\", \"ref:refs/heads/main\"]."
  type        = list(string)
}

variable "role_assignments" {
  description = "Least-privilege RBAC: key => { scope, role }."
  type = map(object({
    scope = string
    role  = string
  }))
  default = {}
}

variable "owners" {
  type    = list(string)
  default = []
}
