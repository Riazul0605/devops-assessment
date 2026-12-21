# Kubernetes notes

1. Build and push the image to Docker Hub.
2. Replace `DOCKERHUB_USERNAME` in deployment.yaml with your Docker Hub username.
3. `kubectl apply -k k8s/`
4. For local access: `kubectl port-forward -n devops-assessment svc/devops-app 8081:80`
5. For HPA: install Metrics Server in Kind and verify `kubectl top pods -n devops-assessment`.
6. Ingress is optional; install an ingress controller before applying ingress.yaml.
7. Create real Secrets out-of-band; `secret.example.yaml` is a template and is deliberately excluded from kustomization.
