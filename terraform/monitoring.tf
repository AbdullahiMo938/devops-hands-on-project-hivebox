# The app's namespace. Created here because the CI deploy role may only work
# *inside* it, not create namespaces.
resource "kubernetes_namespace" "app" {
  metadata {
    name = var.app_namespace
  }
  depends_on = [module.eks]
}

# --- Monitoring: Prometheus, Grafana, Alertmanager ---------------------------
# kube-prometheus-stack also brings node-exporter (node CPU/memory/disk) and
# kube-state-metrics (pods, deployments, restarts) for infrastructure
# monitoring. The app's own ServiceMonitor, alerts and dashboard ship with its
# Helm chart (charts/hivebox).
resource "random_password" "grafana_admin" {
  length  = 24
  special = false
}

resource "helm_release" "kube_prometheus_stack" {
  name             = "kube-prometheus-stack"
  repository       = "https://prometheus-community.github.io/helm-charts"
  chart            = "kube-prometheus-stack"
  version          = "96.9.1" # pinned for repeatable installs; bump deliberately
  namespace        = "monitoring"
  create_namespace = true
  timeout          = 900

  values = [file("${path.module}/../infrastructure/monitoring/kube-prometheus-stack-values.yaml")]

  set_sensitive {
    name  = "grafana.adminPassword"
    value = random_password.grafana_admin.result
  }

  depends_on = [module.eks]
}
