# GitHub Actions → AWS with OIDC: no AWS keys stored in GitHub.
#
# 1. Each workflow run gets a signed token from GitHub's OIDC provider.
# 2. AWS checks the token against the provider below and the role's trust
#    policy (right repo, right branch, right audience).
# 3. AWS returns credentials that expire within the hour.

resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 1 : 0

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  # AWS now trusts GitHub's certificate authority directly, but the field is
  # still accepted, so the published thumbprints are kept for older providers.
  thumbprint_list = [
    "6938fd4d98bab03faadb97b34396831e3780aea1",
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd",
  ]
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 0 : 1
  url   = "https://token.actions.githubusercontent.com"
}

locals {
  github_oidc_provider_arn = (var.create_github_oidc_provider
    ? aws_iam_openid_connect_provider.github[0].arn
  : data.aws_iam_openid_connect_provider.github[0].arn)
}

# Trust policy shared by both CI roles: WHO may assume them.
data "aws_iam_policy_document" "github_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }

    # The token must be meant for AWS STS...
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # ...and come from this repository's main branch only. Forks, pull
    # requests and other branches are refused.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repo}:ref:refs/heads/${var.github_branch}"]
    }
  }
}

# ---------------------------------------------------------------------------
# App deploy role (app.yaml). Least privilege.
# ---------------------------------------------------------------------------
resource "aws_iam_role" "github_deploy" {
  name                 = "${var.cluster_name}-github-deploy"
  description          = "Assumed by GitHub Actions via OIDC to deploy HiveBox to EKS"
  assume_role_policy   = data.aws_iam_policy_document.github_trust.json
  max_session_duration = 3600 # credentials last at most 1 hour
}

# In AWS it can only look up this one cluster (enough for
# `aws eks update-kubeconfig`). What it may do *inside* Kubernetes is limited
# separately by its EKS access entry in eks.tf: the app namespace only.
data "aws_iam_policy_document" "github_deploy" {
  statement {
    actions   = ["eks:DescribeCluster"]
    resources = [module.eks.cluster_arn]
  }
}

resource "aws_iam_role_policy" "github_deploy" {
  name   = "describe-hivebox-cluster"
  role   = aws_iam_role.github_deploy.id
  policy = data.aws_iam_policy_document.github_deploy.json
}

# ---------------------------------------------------------------------------
# Terraform role (infra.yaml). Creating VPCs, EKS clusters and IAM roles needs
# broad permissions, so this role is powerful; it is protected by being usable
# only from the main branch, never from pull requests.
# ---------------------------------------------------------------------------
resource "aws_iam_role" "github_terraform" {
  name                 = "${var.cluster_name}-github-terraform"
  description          = "Assumed by GitHub Actions via OIDC to run terraform apply"
  assume_role_policy   = data.aws_iam_policy_document.github_trust.json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "github_terraform" {
  role       = aws_iam_role.github_terraform.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}
