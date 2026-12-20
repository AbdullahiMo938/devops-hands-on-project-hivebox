module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.37"

  cluster_name    = var.cluster_name
  cluster_version = var.kubernetes_version

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.public_subnets

  cluster_endpoint_public_access  = true
  cluster_endpoint_private_access = true

  eks_managed_node_groups = {
    main = {
      subnet_ids = module.vpc.public_subnets

      # Two t3.medium nodes: room for the app, Valkey and the monitoring stack.
      instance_types = [var.node_instance_type]

      min_size     = 1
      max_size     = 3
      desired_size = 2

      # CRITICAL FIX
      enable_public_ip = true
    }
  }

  # Cluster access is listed explicitly instead of "whoever ran terraform
  # apply": otherwise the first CI run (a different identity) would replace
  # your own admin access with the CI role's.
  enable_cluster_creator_admin_permissions = false

  access_entries = merge(
    # The Terraform CI role manages everything, so it needs cluster-admin.
    {
      terraform = {
        principal_arn = aws_iam_role.github_terraform.arn
        policy_associations = {
          admin = {
            policy_arn   = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
            access_scope = { type = "cluster" }
          }
        }
      }

      # The app deploy role can only edit resources in the app's namespace:
      # no cluster-wide permissions, no access to kube-system or monitoring.
      github_deploy = {
        principal_arn = aws_iam_role.github_deploy.arn
        policy_associations = {
          app_namespace = {
            policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"
            access_scope = {
              type       = "namespace"
              namespaces = [var.app_namespace]
            }
          }
        }
      }
    },

    # Humans who use kubectl, e.g. your own IAM user.
    {
      for i, arn in var.cluster_admin_arns : "admin_${i}" => {
        principal_arn = arn
        policy_associations = {
          admin = {
            policy_arn   = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
            access_scope = { type = "cluster" }
          }
        }
      }
    }
  )
}
