{{- define "opencode.selectorLabels" -}}
app.kubernetes.io/name: opencode
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "opencode.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{ include "opencode.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "opencode.image" -}}
{{ printf "%s:%s" .Values.image.repository (.Values.image.tag | default .Chart.AppVersion) }}
{{- end }}

{{- define "opencode.sshImage" -}}
{{ printf "%s:%s" .Values.ssh.image.repository (.Values.ssh.image.tag | default .Chart.AppVersion) }}
{{- end }}

{{- define "opencode.pairUrls" -}}
{{- if and .Values.ingress.enabled .Values.ingress.hosts -}}
{{- $urls := list -}}
{{- range .Values.ingress.hosts -}}
{{- if .host -}}
{{- $urls = append $urls (printf "https://%s" (.host | trimSuffix "/")) -}}
{{- end -}}
{{- end -}}
{{- join " " $urls -}}
{{- end -}}
{{- end }}

{{- define "opencode.env" -}}
- name: HOME
  value: /home/opencode
- name: OPENCODE_CONFIG_DIR
  value: /home/opencode/.config/opencode
- name: XDG_DATA_HOME
  value: /home/opencode/.local/share
- name: XDG_STATE_HOME
  value: /home/opencode/.local/state
- name: XDG_CACHE_HOME
  value: /home/opencode/.cache
{{- if not .Values.fileWatcher.enabled }}
- name: OPENCODE_FILEWATCHER_DISABLE
  value: "true"
{{- end }}
{{- with include "opencode.pairUrls" . }}
- name: OPENCODE_PAIR_URLS
  value: {{ . | quote }}
{{- end }}
- name: OPENCODE_SERVER_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ .Values.existingSecret.name }}
      key: {{ .Values.existingSecret.passwordKey }}
{{- end }}

{{- define "opencode.healthcheck" -}}
auth=$(printf 'opencode:%s' "$OPENCODE_SERVER_PASSWORD" | base64 | tr -d '\n')
wget -q -O /dev/null --header="Authorization: Basic $auth" "http://127.0.0.1:4000/api/info"
{{- end }}
