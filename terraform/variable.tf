variable "region" {
  description = "AWS Region"
  default     = "eu-west-2"
}

variable "cluster_name" {
  description = "EKS Cluster Name"
  default     = "hivebox-london-cluster"
}

variable "image_tag" {
  description = "Docker image tag (passed by the infra workflow; not used by any resource yet)"
  type        = string
  default     = "latest"
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version, e.g. \"1.34\". null uses EKS's current default, which avoids paying for extended support on an old version."
  type        = string
  default     = null
}

variable "node_instance_type" {
  description = "EC2 type for the worker nodes. t3.medium is the smallest that fits the monitoring stack (t3.small allows only 11 pods per node)."
  type        = string
  default     = "t3.medium"
}

variable "app_namespace" {
  description = "Kubernetes namespace the app is deployed to. The CI deploy role can only change this namespace."
  type        = string
  default     = "hivebox"
}

variable "cluster_admin_arns" {
  description = "IAM users/roles (besides the Terraform CI role) that get cluster-admin, e.g. your own IAM user for kubectl. Needed for the first, local apply."
  type        = list(string)
  default     = []
}

# --- GitHub Actions OIDC ---

variable "github_repo" {
  description = "GitHub repository (owner/name) allowed to use the CI roles through OIDC."
  type        = string
  default     = "AbdullahiMo938/devops-hands-on-project-hivebox"
}

variable "github_branch" {
  description = "Only workflow runs on this branch may assume the CI roles."
  type        = string
  default     = "main"
}

variable "create_github_oidc_provider" {
  description = "An AWS account can have only one GitHub OIDC provider. Set to false if it already exists."
  type        = bool
  default     = true
}
