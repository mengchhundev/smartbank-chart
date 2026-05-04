{{/*
Expand the name of the chart.
*/}}
{{- define "smartbank.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "smartbank.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{/*
Chart label (name + version).
*/}}
{{- define "smartbank.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels applied to every resource.
*/}}
{{- define "smartbank.labels" -}}
helm.sh/chart: {{ include "smartbank.chart" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}

{{/*
Selector labels for a given component.
Usage: {{ include "smartbank.selectorLabels" (dict "component" "auth-service" "context" .) }}
*/}}
{{- define "smartbank.selectorLabels" -}}
app.kubernetes.io/name: {{ .component }}
app.kubernetes.io/instance: {{ .context.Release.Name }}
{{- end }}

{{/*
Namespace helper — use global.namespace if set, else Release.Namespace.
*/}}
{{- define "smartbank.namespace" -}}
{{- if .Values.global.namespace }}
{{- .Values.global.namespace }}
{{- else }}
{{- .Release.Namespace }}
{{- end }}
{{- end }}

{{/*
Full image reference for a SmartBank service.
Usage: {{ include "smartbank.image" (dict "name" .Values.authService.image.name "context" .) }}
*/}}
{{- define "smartbank.image" -}}
{{- printf "%s/%s:%s" .context.Values.global.imageRegistry .name .context.Values.global.imageTag }}
{{- end }}

{{/*
Eureka service URL — always points to the in-cluster discovery-server.
*/}}
{{- define "smartbank.eurekaUrl" -}}
{{- printf "http://eureka:$(EUREKA_PASSWORD)@discovery-server:%d/eureka/" (int .Values.discoveryServer.service.port) }}
{{- end }}

{{/*
Config server URL.
*/}}
{{- define "smartbank.configServerUrl" -}}
{{- printf "http://config:$(CONFIG_SERVER_PASSWORD)@config-server:%d" (int .Values.configServer.service.port) }}
{{- end }}

{{/*
Zipkin tracing endpoint.
*/}}
{{- define "smartbank.zipkinUrl" -}}
{{- printf "http://zipkin:%d/api/v2/spans" (int .Values.zipkin.service.port) }}
{{- end }}

{{/*
Kafka bootstrap servers.
*/}}
{{- define "smartbank.kafkaBootstrap" -}}
{{- printf "kafka:%d" (int .Values.kafka.service.port) }}
{{- end }}

{{/*
Standard liveness probe for Spring Boot actuator.
Usage: {{ include "smartbank.livenessProbe" (dict "port" 8081 "config" .Values.authService) }}
*/}}
{{- define "smartbank.livenessProbe" -}}
livenessProbe:
  httpGet:
    path: /actuator/health/liveness
    port: {{ .port }}
  initialDelaySeconds: {{ .config.livenessProbe.initialDelaySeconds }}
  periodSeconds: {{ .config.livenessProbe.periodSeconds }}
  failureThreshold: 3
{{- end }}

{{/*
Standard readiness probe for Spring Boot actuator.
*/}}
{{- define "smartbank.readinessProbe" -}}
readinessProbe:
  httpGet:
    path: /actuator/health/readiness
    port: {{ .port }}
  initialDelaySeconds: {{ .config.readinessProbe.initialDelaySeconds }}
  periodSeconds: {{ .config.readinessProbe.periodSeconds }}
  failureThreshold: 3
{{- end }}

{{/*
ServiceAccount name.
*/}}
{{- define "smartbank.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default "smartbank" .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}
