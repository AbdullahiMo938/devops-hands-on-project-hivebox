{{/*
Common template helpers for this chart.
*/}}

{{- define "hivebox.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Full name: "<release>-<chart>", or just "<release>" when it already contains
the chart name (so `helm install hivebox ./charts` gives "hivebox", not
"hivebox-hivebox").
*/}}
{{- define "hivebox.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := include "hivebox.name" . -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "hivebox.labels" -}}
app.kubernetes.io/name: {{ include "hivebox.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name (.Chart.Version | replace "+" "_") }}
{{- end -}}

{{- define "hivebox.selectorLabels" -}}
app.kubernetes.io/name: {{ include "hivebox.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/* Labels that pick out the API pods only (not Valkey). */}}
{{- define "hivebox.apiSelectorLabels" -}}
{{ include "hivebox.selectorLabels" . }}
app.kubernetes.io/component: api
{{- end -}}

{{- define "hivebox.valkeySelectorLabels" -}}
{{ include "hivebox.selectorLabels" . }}
app.kubernetes.io/component: valkey
{{- end -}}

{{- define "hivebox.valkeyName" -}}
{{- printf "%s-valkey" (include "hivebox.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}
