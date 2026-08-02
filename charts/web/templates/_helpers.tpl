{{/* Release name is the app name; apps are one-per-namespace so no suffixing. */}}
{{- define "web.name" -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "web.labels" -}}
app.kubernetes.io/name: {{ include "web.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: homelab
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" }}
{{- end -}}

{{- define "web.selectorLabels" -}}
app.kubernetes.io/name: {{ include "web.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/* Name of the Secret that ExternalSecret writes and the pod consumes. */}}
{{- define "web.secretName" -}}
{{ include "web.name" . }}-env
{{- end -}}

{{/* Bitwarden key prefix inside the shared `homelab` project. */}}
{{- define "web.secretPrefix" -}}
{{ .Values.secrets.prefix | default (include "web.name" .) }}
{{- end -}}

{{- define "web.fqdn" -}}
{{- required "hostname is required (set web.hostname in apps/<name>/values.yaml)" .Values.hostname -}}.{{- required "domain is required" .Values.domain -}}
{{- end -}}

{{- define "web.imageRef" -}}
{{- $repo := required "image.repository is required" .Values.image.repository -}}
{{- $tag  := required "image.tag is required" .Values.image.tag -}}
{{- printf "%s:%s" $repo $tag -}}
{{- end -}}
