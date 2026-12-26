{{/*
Kubernetes recommended labels. Every rendered resource carries these.
*/}}
{{- define "petclinic-service.labels" -}}
app.kubernetes.io/name: {{ required "name is required (set in helm-values/{service}.yaml)" .Values.name }}
app.kubernetes.io/part-of: petclinic
app.kubernetes.io/managed-by: Helm
app.kubernetes.io/component: {{ .Values.component }}
environment: {{ .Values.environment | quote }}
{{- end -}}

{{/*
Selector labels. Must stay stable across upgrades (Deployment selector is immutable).
*/}}
{{- define "petclinic-service.selectorLabels" -}}
app.kubernetes.io/name: {{ .Values.name }}
app.kubernetes.io/part-of: petclinic
{{- end -}}

{{/*
Full image reference: {registry}/{name}:{tag}
*/}}
{{- define "petclinic-service.image" -}}
{{ required "image.registry is required (set in helm-values/{dev,prod}.yaml)" .Values.image.registry }}/{{ required "image.name is required (set in helm-values/{service}.yaml)" .Values.image.name }}:{{ required "image.tag is required (commit SHA)" .Values.image.tag }}
{{- end -}}
