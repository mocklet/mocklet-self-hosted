{{- define "runner.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "runner.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "runner.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{ include "runner.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "runner.selectorLabels" -}}
app.kubernetes.io/name: {{ include "runner.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: runner
{{- end }}

{{- define "runner.image" -}}
{{- printf "%s:%s" .Values.image.repository (.Values.image.tag | default .Chart.AppVersion) }}
{{- end }}

{{- define "runner.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "runner.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "runner.secretName" -}}
{{- default (include "runner.fullname" .) .Values.runner.existingSecret }}
{{- end }}

{{- define "runner.secretKey" -}}
{{- if .Values.runner.existingSecret }}{{ .Values.runner.existingSecretKey | default "token" }}{{ else }}token{{ end }}
{{- end }}

{{- define "runner.pvcName" -}}
{{- default (printf "%s-cache" (include "runner.fullname" .)) .Values.cache.persistence.existingClaim }}
{{- end }}

{{- define "runner.persistentCache" -}}
{{- if and .Values.cache.enabled .Values.cache.persistence.enabled }}true{{ end }}
{{- end }}

{{- define "runner.imagePullSecrets" -}}
{{- with .Values.image.pullSecrets }}
imagePullSecrets:
{{- range . }}
{{- if kindIs "string" . }}
  - name: {{ . }}
{{- else }}
  - {{ toYaml . | nindent 4 | trim }}
{{- end }}
{{- end }}
{{- end }}
{{- end }}

{{- define "runner.validate" -}}
{{- if and (not .Values.runner.token) (not .Values.runner.existingSecret) -}}
  {{- fail "set runner.token or runner.existingSecret: create a runner token in Workspace settings > Runners" -}}
{{- end -}}
{{- if and .Values.runner.token .Values.runner.existingSecret -}}
  {{- fail "set either runner.token or runner.existingSecret, not both" -}}
{{- end -}}
{{- if and .Values.runner.token (not (hasPrefix "mrt_" .Values.runner.token)) -}}
  {{- fail "runner.token must be a runner token (mrt_...), not a service or personal token" -}}
{{- end -}}
{{- if and .Values.runner.cloudUrl (not (hasPrefix "https://" .Values.runner.cloudUrl)) -}}
  {{- fail "runner.cloudUrl must start with https://" -}}
{{- end -}}
{{- if and (include "runner.persistentCache" .) (gt (int .Values.replicaCount) 1) -}}
  {{- fail "cache.persistence needs replicaCount: 1 (runners must not share a cache); with more replicas keep the per-pod emptyDir cache (cache.persistence.enabled=false)" -}}
{{- end -}}
{{- if and (include "runner.persistentCache" .) (not .Values.cache.persistence.existingClaim) (empty .Values.cache.persistence.accessModes) -}}
  {{- fail "cache.persistence.accessModes must not be empty" -}}
{{- end -}}
{{- if and .Values.ingress.enabled .Values.ingress.wildcardHost (hasPrefix "*" .Values.ingress.wildcardHost) -}}
  {{- fail "ingress.wildcardHost is the base domain without \"*.\" (for example mocks.example.com); the chart adds the wildcard" -}}
{{- end -}}
{{- if and .Values.ingress.enabled (not .Values.ingress.host) (not .Values.ingress.wildcardHost) -}}
  {{- fail "ingress.enabled needs ingress.host (path routing) or ingress.wildcardHost (host routing)" -}}
{{- end -}}
{{- if and .Values.ingress.enabled .Values.ingress.host (not .Values.runner.pathRouting) -}}
  {{- fail "ingress.host serves mocks only with runner.pathRouting=true; set it, or leave ingress.host empty and use ingress.wildcardHost" -}}
{{- end -}}
{{- if and .Values.ingress.enabled .Values.ingress.tls.enabled (not .Values.ingress.tls.secretName) -}}
  {{- fail "ingress.tls.secretName is required when ingress.tls.enabled is true" -}}
{{- end -}}
{{- end }}
