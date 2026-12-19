{{/*
Expand the name of the chart.
*/}}
{{- define "mocklet.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "mocklet.fullname" -}}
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

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "mocklet.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels.
*/}}
{{- define "mocklet.labels" -}}
helm.sh/chart: {{ include "mocklet.chart" . }}
{{ include "mocklet.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Base selector labels.
*/}}
{{- define "mocklet.selectorLabels" -}}
app.kubernetes.io/name: {{ include "mocklet.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Component-scoped labels (expects dict "context" . "component" "<role>").
*/}}
{{- define "mocklet.componentLabels" -}}
{{ include "mocklet.labels" .context }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{/*
Component-scoped selector labels (expects dict "context" . "component" "<role>").
*/}}
{{- define "mocklet.componentSelectorLabels" -}}
{{ include "mocklet.selectorLabels" .context }}
app.kubernetes.io/component: {{ .component }}
{{- end }}

{{/*
Container image reference.
*/}}
{{- define "mocklet.image" -}}
{{- $tag := .Values.image.tag | default .Chart.AppVersion -}}
{{- printf "%s:%s" .Values.image.repository $tag }}
{{- end }}

{{/*
Name of the ServiceAccount to use.
*/}}
{{- define "mocklet.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "mocklet.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Effective domain, mockDomain and publicUrl values.
*/}}
{{- define "mocklet.domain" -}}
{{- required "domain is required (set e.g. --set domain=mocklet.example.com)" .Values.domain -}}
{{- end }}

{{- define "mocklet.mockDomain" -}}
{{- .Values.mockDomain | default (include "mocklet.domain" .) -}}
{{- end }}

{{- define "mocklet.publicUrl" -}}
{{- .Values.publicUrl | default (printf "https://%s" (include "mocklet.domain" .)) -}}
{{- end }}

{{/*
Name of the primary application Secret.
*/}}
{{- define "mocklet.secretName" -}}
{{- if .Values.existingSecret }}
{{- .Values.existingSecret }}
{{- else }}
{{- include "mocklet.fullname" . }}
{{- end }}
{{- end }}

{{/*
Key names in the primary application Secret.
*/}}
{{- define "mocklet.jwtSecretKey" -}}
{{- if .Values.existingSecret }}
{{- .Values.existingSecretKeys.jwtSecret | default "jwtSecret" }}
{{- else }}
{{- "jwtSecret" }}
{{- end }}
{{- end }}

{{- define "mocklet.secretKeyKey" -}}
{{- if .Values.existingSecret }}
{{- .Values.existingSecretKeys.secretKey | default "secretKey" }}
{{- else }}
{{- "secretKey" }}
{{- end }}
{{- end }}

{{/*
Secret name and key holding the MySQL password for the Deployment.
*/}}
{{- define "mocklet.mysqlSecretName" -}}
{{- if .Values.mysql.existingSecret }}
{{- .Values.mysql.existingSecret }}
{{- else if .Values.existingSecret }}
{{- .Values.existingSecret }}
{{- else }}
{{- include "mocklet.fullname" . }}
{{- end }}
{{- end }}

{{- define "mocklet.mysqlSecretKey" -}}
{{- if .Values.mysql.existingSecret }}
{{- .Values.mysql.existingSecretKey | default "mysqlPassword" }}
{{- else if .Values.existingSecret }}
{{- .Values.existingSecretKeys.mysqlPassword | default "mysqlPassword" }}
{{- else }}
{{- "mysqlPassword" }}
{{- end }}
{{- end }}

{{/*
Whether the chart needs a dedicated pre-install/pre-upgrade hook Secret for migrations.
*/}}
{{- define "mocklet.needsMigrateHookSecret" -}}
{{- if and .Values.migrate.job.enabled (not .Values.existingSecret) (not .Values.mysql.existingSecret) -}}
true
{{- end -}}
{{- end }}

{{/*
Secret name and key holding the MySQL password for the migration hook Job.
*/}}
{{- define "mocklet.migrateSecretName" -}}
{{- if include "mocklet.needsMigrateHookSecret" . }}
{{- printf "%s-migrate" (include "mocklet.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- include "mocklet.mysqlSecretName" . }}
{{- end }}
{{- end }}

{{- define "mocklet.migrateSecretKey" -}}
{{- if include "mocklet.needsMigrateHookSecret" . }}
{{- "mysqlPassword" }}
{{- else }}
{{- include "mocklet.mysqlSecretKey" . }}
{{- end }}
{{- end }}

{{/*
Secret name and keys holding S3 credentials.
*/}}
{{- define "mocklet.s3SecretName" -}}
{{- if .Values.s3.existingSecret }}
{{- .Values.s3.existingSecret }}
{{- else }}
{{- printf "%s-s3" (include "mocklet.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{- define "mocklet.s3AccessKeyIdKey" -}}
{{- if .Values.s3.existingSecret }}
{{- .Values.s3.existingSecretKeys.accessKeyId | default "accessKeyId" }}
{{- else }}
{{- "accessKeyId" }}
{{- end }}
{{- end }}

{{- define "mocklet.s3SecretAccessKeyKey" -}}
{{- if .Values.s3.existingSecret }}
{{- .Values.s3.existingSecretKeys.secretAccessKey | default "secretAccessKey" }}
{{- else }}
{{- "secretAccessKey" }}
{{- end }}
{{- end }}

{{/*
PersistentVolumeClaim name.
*/}}
{{- define "mocklet.pvcName" -}}
{{- if .Values.persistence.existingClaim }}
{{- .Values.persistence.existingClaim }}
{{- else }}
{{- printf "%s-data" (include "mocklet.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{/*
MySQL DSN string referencing the MYSQL_PASSWORD env var via Kubernetes $(VAR) substitution.
*/}}
{{- define "mocklet.mysqlDsn" -}}
{{- $host := required "mysql.host is required" .Values.mysql.host -}}
{{- $extra := "" -}}
{{- if .Values.mysql.extraParams -}}
{{- $extra = printf "&%s" .Values.mysql.extraParams -}}
{{- end -}}
{{- printf "%s:$(MYSQL_PASSWORD)@tcp(%s:%d)/%s?parseTime=true%s" .Values.mysql.user $host (int .Values.mysql.port) .Values.mysql.database $extra -}}
{{- end }}

{{/*
Validate chart configuration invariants.
*/}}
{{- define "mocklet.validate" -}}
{{- if ne .Values.mode "all" -}}
  {{- fail (printf "unsupported mode %q: only \"all\" is supported in this chart version" .Values.mode) -}}
{{- end -}}
{{- $_ := include "mocklet.domain" . -}}
{{- $_ := required "mysql.host is required" .Values.mysql.host -}}
{{- if .Values.redis.enabled -}}
  {{- $_ := required "redis.addr is required when redis.enabled is true" .Values.redis.addr -}}
{{- end -}}
{{- if gt (int .Values.replicaCount) 1 -}}
  {{- if not .Values.redis.enabled -}}
    {{- fail "replicaCount > 1 requires Redis: set redis.enabled=true and redis.addr" -}}
  {{- end -}}
  {{- $hasRwx := and .Values.persistence.enabled (has "ReadWriteMany" (.Values.persistence.accessModes | default (list))) -}}
  {{- if and (not .Values.s3.enabled) (not $hasRwx) -}}
    {{- fail "replicaCount > 1 requires shared HAR storage: enable S3 (s3.enabled=true) or use a ReadWriteMany PVC (persistence.accessModes: [ReadWriteMany])" -}}
  {{- end -}}
  {{- if and .Values.persistence.enabled (not $hasRwx) -}}
    {{- fail "replicaCount > 1 cannot share a ReadWriteOnce PVC across pods: set persistence.enabled=false when using S3, or use persistence.accessModes: [ReadWriteMany]" -}}
  {{- end -}}
{{- end -}}
{{- if and .Values.ingress.enabled (not .Values.trustedProxies) -}}
  {{- fail "trustedProxies is required when ingress.enabled is true: set it to the ingress controller pod CIDR (for example 10.244.0.0/16), otherwise client IPs and the request scheme are lost" -}}
{{- end -}}
{{- if and .Values.ingress.enabled .Values.ingress.tls.enabled (not .Values.ingress.tls.secretName) -}}
  {{- fail "ingress.tls.secretName is required when ingress.tls.enabled is true: name the Secret holding the wildcard certificate" -}}
{{- end -}}
{{- if and .Values.metrics.enabled (eq (int .Values.metrics.port) 8080) -}}
  {{- fail "metrics.port must differ from the HTTP port 8080" -}}
{{- end -}}
{{- include "mocklet.validateMcp" . -}}
{{- if .Values.s3.enabled -}}
  {{- $_ := required "s3.endpoint is required when s3.enabled is true" .Values.s3.endpoint -}}
  {{- $_ := required "s3.bucket is required when s3.enabled is true" .Values.s3.bucket -}}
  {{- $_ := required "s3.region is required when s3.enabled is true" .Values.s3.region -}}
  {{- if not .Values.s3.existingSecret -}}
    {{- $_ := required "s3.accessKeyId is required when s3.enabled is true and s3.existingSecret is empty" .Values.s3.accessKeyId -}}
    {{- $_ := required "s3.secretAccessKey is required when s3.enabled is true and s3.existingSecret is empty" .Values.s3.secretAccessKey -}}
  {{- end -}}
{{- end -}}
{{- end }}

{{/*
Render imagePullSecrets entries if configured.
*/}}
{{- define "mocklet.imagePullSecrets" -}}
{{- with .Values.image.pullSecrets -}}
imagePullSecrets:
  {{- range . }}
  {{- if kindIs "string" . }}
  - name: {{ . | quote }}
  {{- else }}
  - name: {{ .name | quote }}
  {{- end }}
  {{- end }}
{{- end }}
{{- end }}

{{/*
Shared environment variables for server workloads (reusable when split roles are added).
*/}}
{{- define "mocklet.commonEnv" -}}
- name: MODE
  value: "Prod"
- name: MOCKLET_DISTRIBUTION
  value: "helm"
- name: MOCKLET_DOMAIN
  value: {{ include "mocklet.domain" . | quote }}
- name: MOCKLET_MOCK_DOMAIN
  value: {{ include "mocklet.mockDomain" . | quote }}
- name: APP_PUBLIC_URL
  value: {{ include "mocklet.publicUrl" . | quote }}
{{- with .Values.trustedProxies }}
- name: MOCKLET_TRUSTED_PROXIES
  value: {{ . | quote }}
{{- end }}
- name: MOCKLET_DATA_DIR
  value: "/data"
- name: MOCKLET_LEADER_ELECTION
  value: {{ .Values.leaderElection | toString | quote }}
- name: MYSQL_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ include "mocklet.mysqlSecretName" . }}
      key: {{ include "mocklet.mysqlSecretKey" . }}
- name: MYSQL_DSN
  value: {{ include "mocklet.mysqlDsn" . | quote }}
- name: JWT_SECRET
  valueFrom:
    secretKeyRef:
      name: {{ include "mocklet.secretName" . }}
      key: {{ include "mocklet.jwtSecretKey" . }}
- name: MOCKLET_SECRET_KEY
  valueFrom:
    secretKeyRef:
      name: {{ include "mocklet.secretName" . }}
      key: {{ include "mocklet.secretKeyKey" . }}
{{- if .Values.redis.enabled }}
- name: MOCKLET_REDIS
  value: "on"
- name: REDIS_ADDR
  value: {{ required "redis.addr is required when redis.enabled is true" .Values.redis.addr | quote }}
{{- else }}
- name: MOCKLET_REDIS
  value: "off"
{{- end }}
{{- if .Values.s3.enabled }}
- name: HAR_STORAGE
  value: "s3"
- name: S3_ENDPOINT
  value: {{ .Values.s3.endpoint | quote }}
- name: S3_BUCKET
  value: {{ .Values.s3.bucket | quote }}
- name: S3_REGION
  value: {{ .Values.s3.region | quote }}
- name: S3_ACCESS_KEY_ID
  valueFrom:
    secretKeyRef:
      name: {{ include "mocklet.s3SecretName" . }}
      key: {{ include "mocklet.s3AccessKeyIdKey" . }}
- name: S3_SECRET_ACCESS_KEY
  valueFrom:
    secretKeyRef:
      name: {{ include "mocklet.s3SecretName" . }}
      key: {{ include "mocklet.s3SecretAccessKeyKey" . }}
{{- end }}
{{- end }}

{{/*
Remote MCP server and the OAuth server inside Mocklet (docs/mcp.md).
The OAuth server is on when oauth.enabled or mcp.enabled is true.
*/}}
{{- define "mocklet.oauthEnabled" -}}
{{- if or .Values.oauth.enabled .Values.mcp.enabled -}}
true
{{- end -}}
{{- end }}

{{- define "mocklet.mcpFullname" -}}
{{- printf "%s-mcp" (include "mocklet.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "mocklet.internalServiceName" -}}
{{- printf "%s-internal" (include "mocklet.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "mocklet.mcpImage" -}}
{{- printf "%s:%s" .Values.mcp.image.repository (required "mcp.image.tag is required" .Values.mcp.image.tag) }}
{{- end }}

{{- define "mocklet.oauthIssuer" -}}
{{- .Values.oauth.issuer | default (printf "https://%s" (include "mocklet.domain" .)) | trimSuffix "/" -}}
{{- end }}

{{- define "mocklet.mcpPublicUrl" -}}
{{- .Values.mcp.publicUrl | default (printf "https://%s/mcp" (include "mocklet.domain" .)) -}}
{{- end }}

{{/*
Secret with the token-exchange token and the upload signing key.
*/}}
{{- define "mocklet.mcpSecretName" -}}
{{- if .Values.mcp.existingSecret }}
{{- .Values.mcp.existingSecret }}
{{- else }}
{{- include "mocklet.mcpFullname" . }}
{{- end }}
{{- end }}

{{- define "mocklet.mcpInternalTokenKey" -}}
{{- if .Values.mcp.existingSecret }}
{{- .Values.mcp.existingSecretKeys.internalToken | default "internalToken" }}
{{- else }}
{{- "internalToken" }}
{{- end }}
{{- end }}

{{- define "mocklet.mcpUploadHmacKeyKey" -}}
{{- if .Values.mcp.existingSecret }}
{{- .Values.mcp.existingSecretKeys.uploadHmacKey | default "uploadHmacKey" }}
{{- else }}
{{- "uploadHmacKey" }}
{{- end }}
{{- end }}

{{/*
Environment of the Mocklet server for the OAuth server.
*/}}
{{- define "mocklet.oauthEnv" -}}
- name: MOCKLET_OAUTH
  value: "on"
- name: MOCKLET_INTERNAL_ADDR
  value: {{ printf ":%d" (int .Values.oauth.internalPort) | quote }}
- name: MOCKLET_MCP_INTERNAL_TOKEN
  valueFrom:
    secretKeyRef:
      name: {{ include "mocklet.mcpSecretName" . }}
      key: {{ include "mocklet.mcpInternalTokenKey" . }}
- name: OAUTH_ISSUER
  value: {{ include "mocklet.oauthIssuer" . | quote }}
- name: MCP_RESOURCE_URL
  value: {{ include "mocklet.mcpPublicUrl" . | quote }}
- name: OAUTH_CONSENT_URL
  value: {{ printf "%s/oauth/consent" (include "mocklet.publicUrl" . | trimSuffix "/") | quote }}
{{- with .Values.oauth.signingKey.existingSecret }}
- name: OAUTH_SIGNING_KEY
  valueFrom:
    secretKeyRef:
      name: {{ . }}
      key: {{ $.Values.oauth.signingKey.key | default "signingKey" }}
{{- end }}
{{- end }}

{{/*
Validate the MCP and OAuth settings.
*/}}
{{- define "mocklet.validateMcp" -}}
{{- if include "mocklet.oauthEnabled" . -}}
  {{- $port := int .Values.oauth.internalPort -}}
  {{- if or (eq $port 8080) (and .Values.metrics.enabled (eq $port (int .Values.metrics.port))) -}}
    {{- fail "oauth.internalPort must differ from the HTTP port 8080 and metrics.port" -}}
  {{- end -}}
{{- end -}}
{{- if .Values.mcp.enabled -}}
  {{- if not (has .Values.mcp.uploadStorage (list "filesystem" "s3")) -}}
    {{- fail (printf "mcp.uploadStorage must be filesystem or s3, not %q" (toString .Values.mcp.uploadStorage)) -}}
  {{- end -}}
  {{- if and (eq .Values.mcp.uploadStorage "s3") (not .Values.s3.enabled) -}}
    {{- fail "mcp.uploadStorage=s3 uses the s3.* connection: set s3.enabled=true (mcp.s3Bucket can name a separate bucket)" -}}
  {{- end -}}
  {{- if gt (int .Values.mcp.replicaCount) 1 -}}
    {{- if ne .Values.mcp.uploadStorage "s3" -}}
      {{- fail "mcp.replicaCount > 1 requires mcp.uploadStorage=s3: filesystem uploads are local to one pod" -}}
    {{- end -}}
    {{- if not .Values.redis.enabled -}}
      {{- fail "mcp.replicaCount > 1 requires Redis (redis.enabled=true) for shared rate limits" -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- end }}
