# CI/CD Pipeline for Online Boutique

A complete CI/CD pipeline for four services of Google's [Online Boutique](https://github.com/GoogleCloudPlatform/microservices-demo), from a `git push` on GitHub all the way to a running Pod on Minikube, with no manual steps in between.

Built as the mid-project of the **Pulse by Solutions – Future Makers DevOps Internship**.

---

## Table of Contents

1. [Overview](#1-overview)
2. [Architecture](#2-architecture)
3. [CI/CD Pipeline](#3-cicd-pipeline)
4. [Repository Structure](#4-repository-structure)
5. [Kubernetes Manifests](#5-kubernetes-manifests)
6. [Security](#6-security)
7. [Technology Stack](#7-technology-stack)
8. [How to Run Everything](#8-how-to-run-everything)
9. [Jenkins Credentials and Configuration](#9-jenkins-credentials-and-configuration)
10. [Live Demo Flow](#10-live-demo-flow)
11. [Screenshots](#11-screenshots)
12. [Design Decisions and Limitations](#12-design-decisions-and-limitations)
13. [Author](#13-author)

---

## 1. Overview

Online Boutique is a web shop made of 11 microservices in several languages that talk to each other over gRPC. This project owns **four** of them plus the stock Redis:

| Service | Language | Port | Calls / depends on | Unit tests |
|---|---|---|---|---|
| `frontend` | Go | 8080 | all services below | `go test ./...` |
| `productcatalogservice` | Go | 3550 | none (reads a JSON file) | `go test ./...` |
| `currencyservice` | Node.js | 7000 | none | `npm test` |
| `cartservice` | C# (.NET) | 7070 | `redis-cart:6379` | `dotnet test` |
| `redis-cart` | Redis | 6379 | none (used by cartservice) | not applicable (stock image) |
| `shippingservice` | Go | 50051 | none |  stock image, no pipeline (extra service, not required by the brief) |

Each service has **its own declarative Jenkins pipeline**. A commit on GitHub triggers the pipeline, which tests, analyses, builds, scans, publishes and deploys the new image to Minikube.

> `shippingservice` is deployed in addition to the required services. The other services the frontend normally calls (recommendation, checkout, ad) are **not** part of this project, so the matching pages of the shop show errors by design. This reduced version exists for the pipeline exercise, not as a full shop.

---

## 2. Architecture
![Architecture diagram](docs/architecture/architecture.png)


How the pieces talk to each other:

- The browser reaches only the **Ingress**, which exposes only the `frontend`.
- The `frontend` is the only HTTP service. It calls the other services over **gRPC** using the Kubernetes Service names as host names.
- `cartservice` stores carts in `redis-cart`.
- **NetworkPolicies** deny all traffic inside the namespace (`default-deny-all`), then allow only what is needed: DNS (`allow-dns`), Ingress to the frontend (`allow-ingress-to-frontend`), the frontend's egress to the product catalog, currency, cart and shipping services, the cart service's egress, and cart to Redis (`allow-cart-to-redis`).



---

## 3. CI/CD Pipeline

```mermaid
flowchart LR
    DEV["Developer: git push"] --> GH["GitHub repository"]
    GH -->|"Poll SCM / webhook"| J["Jenkins"]

    subgraph PIPE["Declarative pipeline (one per service)"]
        direction LR
        S1["1. Checkout"] --> S2["2. Unit tests"]
        S2 --> S3["3. SonarQube analysis"]
        S3 --> S4["4. Quality Gate"]
        S4 --> S5["5. Build image (short SHA tag)"]
        S5 --> S6["6. Trivy scan"]
        S6 --> S7["7. Push to Docker Hub"]
        S7 --> S8["8. Deploy with kubectl"]
        S8 --> S9["9. Verify rollout"]
    end

    J --> S1
    S7 --> DH[("Docker Hub")]
    S8 --> K8S["Minikube: namespace boutique"]
    S9 -->|"Slack notification"| SL["Slack"]
```

| # | Stage | What it does | When the build fails |
|---|---|---|---|
| 1 | **Checkout** | Jenkins pulls the code from GitHub. | Repository not reachable. |
| 2 | **Unit tests** | `go test ./...`, `npm test` or `dotnet test`, depending on the service. | Any test fails. |
| 3 | **SonarQube analysis** | Static code analysis sent to the SonarQube server. | Analysis error. |
| 4 | **Quality Gate** | The pipeline waits for the Quality Gate result. | Gate status is not `OK`. |
| 5 | **Build image** | `docker build`, tagged with the **short commit SHA** (never `latest`). | Build error. |
| 6 | **Scan image** | Trivy scans the image before it is pushed. | `HIGH` or `CRITICAL` findings. |
| 7 | **Push image** | Pushes to Docker Hub using Jenkins credentials. | Authentication or network error. |
| 8 | **Deploy** | `kubectl set image` rolls the new tag out to Minikube. | `kubectl` error. |
| 9 | **Verify** | `kubectl rollout status` waits for the rollout to finish. | Rollout does not finish in time. |

**Trigger:** *"GitHub webhook"*.

**Image tags:** every image is tagged `<dockerhub-user>/<service>:<short-commit-sha>`, so a running Pod can always be traced back to the commit that produced it.

**Notifications:**  pipelines post a success or failure message to a Slack channel.

**Rollback:** (`kubectl rollout undo`)

---

## 4. Repository Structure

```text
CI-CD-Project-Pulse-Internship/
├── services/
│   ├── frontend/
│   │   ├── Dockerfile
│   │   ├── Jenkinsfile
│   │   └── ...                     # Go source code
│   ├── productcatalogservice/
│   │   ├── Dockerfile
│   │   ├── Jenkinsfile
│   │   └── ...                     # Go source code
│   ├── currencyservice/
│   │   ├── Dockerfile
│   │   ├── Jenkinsfile
│   │   └── ...                     # Node.js source code
│   └── cartservice/
│       ├── Jenkinsfile
│       ├── src/
│       │   ├── Dockerfile          # stays one folder deeper, as in the original repo
│       │   └── ...                 # C# source code
│       └── tests/                  # dotnet tests
├── k8s/
│   ├── namespace.yaml
│   ├── configmap.yaml
│   ├── redis-cart.yaml
│   ├── productcatalogservice.yaml
│   ├── currencyservice.yaml
│   ├── cartservice.yaml
│   ├── frontend.yaml
│   ├── shipping-service.yaml
│   ├── ingress.yaml
│   ├── network-policies.yaml
│   ├── network-policies-egress.yaml
│   └── jenkins-rbac.yaml
├── docs/
│   ├── architecture/
│   └── screenshots/
├── install_tools.sh                # installs every tool the pipelines need
└── README.md
```

The service source code is copied from `src/<service>` of the original repository and keeps its internal layout. The Dockerfiles are the original ones; the Jenkinsfiles and the Kubernetes manifests are written from scratch.

---

## 5. Kubernetes Manifests

All resources live in the dedicated namespace **`boutique`**.

| File | Contents |
|---|---|
| `namespace.yaml` | Namespace `boutique` |
| `configmap.yaml` | `boutique-config`: the service addresses the `frontend` and `cartservice` read as environment variables |
| `redis-cart.yaml` | Deployment + Service for the stock Redis |
| `productcatalogservice.yaml` | Deployment + Service |
| `currencyservice.yaml` | Deployment + Service |
| `cartservice.yaml` | Deployment + Service |
| `frontend.yaml` | Deployment + Service |
| `shipping-service.yaml` | Deployment + Service for the shipping service (extra, port 50051) |
| `ingress.yaml` | Ingress `boutique-ingress` exposing the `frontend` at `boutique.local` |
| `network-policies.yaml` | Default deny, DNS, and the ingress-side allow rules |
| `network-policies-egress.yaml` | The egress-side allow rules for the frontend and cartservice |
| `jenkins-rbac.yaml` | ServiceAccount and RBAC used by Jenkins to deploy to the `boutique` namespace |

### Probes and resources

| Workload | Readiness / liveness probe | Requests | Limits |
|---|---|---|---|
| `frontend` | HTTP GET `/_healthz` on 8080 | 100m CPU / 64Mi | 200m CPU / 128Mi |
| `productcatalogservice` | gRPC on 3550 | 100m CPU / 64Mi | 200m CPU / 128Mi |
| `currencyservice` | gRPC on 7000 | 100m CPU / 64Mi | 200m CPU / 128Mi |
| `cartservice` | gRPC on 7070 | 200m CPU / 64Mi | 300m CPU / 128Mi |
| `redis-cart` | TCP socket on 6379 | 70m CPU / 128Mi | 125m CPU / 256Mi |

> The gRPC services use native Kubernetes `grpc` probes (health checking protocol). Redis speaks neither HTTP nor gRPC, so it uses a TCP probe.

### Configuration

The `frontend` panics at startup if any of its service-address variables is empty. Besides the three addresses the project needs (`PRODUCT_CATALOG_SERVICE_ADDR`, `CURRENCY_SERVICE_ADDR`, `CART_SERVICE_ADDR`), the `ConfigMap` therefore also holds **placeholder** addresses for services that are not deployed (recommendation, checkout, ad, shopping assistant). `cartservice` reads `REDIS_ADDR` from the same `ConfigMap`.

---

## 6. Security

| Area | What was done |
|---|---|
| **Non-root containers** | `runAsNonRoot: true` and `runAsUser: 1000` in every container. |
| **Read-only filesystem** | `readOnlyRootFilesystem: true`; Redis writes to an `emptyDir` mounted on `/data`. |
| **Image scanning** | Trivy scans every image **before** it is pushed and fails the build on `HIGH` or `CRITICAL` findings. |
| **Code quality** | SonarQube analysis with a Quality Gate that the pipeline waits for. |
| **Network isolation** | NetworkPolicy: deny all inside the namespace, then allow only the required traffic. The cluster runs Calico (`--cni=calico`), otherwise policies are created but not enforced. |
| **Secrets** | No secret is committed to Git. Docker Hub credentials, the kubeconfig, the Slack webhook and the SonarQube token live **only in Jenkins credentials**. |
| **RBAC** | Jenkins deploys through a dedicated ServiceAccount with limited permissions in the `boutique` namespace (`k8s/jenkins-rbac.yaml`). |
| **Image tags** | Short commit SHA, never `latest`, so every deployment is traceable and reproducible. |

---

## 7. Technology Stack

| Category | Tools |
|---|---|
| Source control | Git, GitHub (feature branch + pull request workflow) |
| CI/CD | Jenkins (declarative pipelines) |
| OS | Ubuntu 24.04 LTS |
| Containers | Docker |
| Registry | Docker Hub |
| Orchestration | Kubernetes on Minikube (Docker driver, Calico CNI, NGINX Ingress addon) |
| Code quality | SonarQube Community (container) |
| Image security | Trivy |
| Notifications | Slack incoming webhook |
| Languages / test runners | Go, Node.js, .NET SDK |

---

## 8. How to Run Everything

### 8.1 Requirements

- Ubuntu 24.04 machine with at least **4 vCPU and 16 GB RAM** (the brief recommends 4 CPUs and 6 GB for Minikube alone; SonarQube needs about 2 GB more).
- A Docker Hub account and an access token with *Read & Write* permission.
- Ports `8080` (Jenkins) and `9000` (SonarQube) reachable from your browser. Restrict them to your own IP.

### 8.2 Install all the tools

```bash
git clone https://github.com/mohammedhamdy102003/CI-CD-Project-Pulse-Internship.git
cd CI-CD-Project-Pulse-Internship
bash install_tools.sh          # run as a normal user, not root
```

The script installs Docker, Java, Jenkins, kubectl, Minikube, Trivy, Go, Node.js and the .NET SDK, starts SonarQube in a container, starts Minikube and gives the `jenkins` user access to Docker and to the cluster. Log out and back in afterwards so the `docker` group is applied, then check:

```bash
docker ps
kubectl get nodes
sudo -u jenkins kubectl get nodes
sudo -u jenkins docker ps
```

### 8.3 Start the cluster (if it is not running)

```bash
minikube start --driver=docker --cni=calico --cpus=4 --memory=6144
minikube addons enable ingress
```

### 8.4 Create the namespace and the base resources

```bash
kubectl apply -f k8s/namespace.yaml
kubectl apply -f k8s/configmap.yaml
kubectl apply -f k8s/redis-cart.yaml
```

The four services are deployed by their pipelines (section 8.6). To deploy everything manually for a first test, build and load the images (`docker build` then `minikube image load`) and run `kubectl apply -f k8s/`.

### 8.5 Configure Jenkins

1. Open `http://<server-ip>:8080`, unlock Jenkins with the initial admin password and create an admin user.
2. Install the plugins: **Docker Pipeline**, **SonarQube Scanner**, plus the suggested plugins (Git, Pipeline).
3. Add the credentials listed in [section 9](#9-jenkins-credentials-and-configuration).
4. Configure the SonarQube server: **Manage Jenkins → System → SonarQube servers**.
5. Open SonarQube at `http://<server-ip>:9000`, change the default password and generate a token for Jenkins.

### 8.6 Create the pipelines

For each of the four services, create a **Pipeline** job:

| Job | Script Path |
|---|---|
| `frontend-pipeline` | `services/frontend/Jenkinsfile` |
| `productcatalogservice-pipeline` | `services/productcatalogservice/Jenkinsfile` |
| `currencyservice-pipeline` | `services/currencyservice/Jenkinsfile` |
| `cartservice-pipeline` | `services/cartservice/Jenkinsfile` |

Common settings: *Definition* = **Pipeline script from SCM**, *SCM* = **Git**, *Repository URL* = this repository, *Branch* = `*/main`. Then enable the trigger ( webhook) and run **Build Now** once.

### 8.7 Open the shop

```bash
echo "$(minikube ip) boutique.local" | sudo tee -a /etc/hosts
kubectl get pods -n boutique
```

Then open `http://boutique.local` in the browser.

If Minikube runs on a remote machine, forward the Ingress port through SSH and map the host name on your own computer:

```bash
ssh -i <key> -L 8081:<minikube-ip>:80 <user>@<server-ip>
# on your computer: add "127.0.0.1 boutique.local" to your hosts file
# then open http://boutique.local:8081
```

---

## 9. Jenkins Credentials and Configuration


| ID / Name | Type | Purpose |
|---|---|---|
| `dockerhub-creds` | Username with password | Docker Hub login (the password is an access token) |
| `jenkins-kubeconfig` | Secret file | Cluster access for the deploy and verify stages |
| `slack-webhook` | Secret text | Slack notifications |
| `sonarqube-server` | SonarQube server configuration | SonarQube analysis and Quality Gate |

All sensitive values live **only** in Jenkins and are not committed to this repository.

---

## 10. Live Demo Flow

The goal: change one line in the frontend, push it, and see the new version running **without touching Jenkins or `kubectl` by hand**.

1. Edit one visible line in the frontend (for example a text in `services/frontend/templates`).
2. Commit and push:
   ```bash
   git add -A
   git commit -m "demo: change frontend text"
   git push
   ```
3. Jenkins detects the push and starts `frontend-pipeline` automatically.
4. After the pipeline turns green, check the rollout and the new image tag:
   ```bash
   kubectl get pods -n boutique
   kubectl get deployment frontend -n boutique -o jsonpath='{.spec.template.spec.containers[0].image}'
   ```
5. Reload the shop in the browser and show the change.

---

## 11. Screenshots

> Add the images to `docs/screenshots/` using these file names.

### Pipelines (one green run per service)

| Service | Screenshot |
|---|---|
| frontend | ![frontend pipeline](docs/screenshots/pipeline-frontend.PNG) |
| productcatalogservice | ![productcatalogservice pipeline](docs/screenshots/pipeline-productcatalogservice.PNG) |
| currencyservice | ![currencyservice pipeline](docs/screenshots/pipeline-currencyservice.PNG) |
| cartservice | ![cartservice pipeline](docs/screenshots/pipeline-cartservice.PNG) |

### Quality, security and registry

| What | Screenshot |
|---|---|
| SonarQube dashboard | ![SonarQube dashboard](docs/screenshots/sonarqube-dashboard.PNG) |
| Trivy scan output | ![Trivy scan](docs/screenshots/trivy-scan.PNG) |
| Images on Docker Hub (short SHA tags) | ![Docker Hub](docs/screenshots/dockerhub-images.PNG) |
| Slack notification | ![Slack notification](docs/screenshots/slack-notification.PNG) |

### Kubernetes and the running shop

| What | Screenshot |
|------|
| `kubectl get pods -n boutique` | ![pods](docs/screenshots/kubectl-get-pods.PNG) |
| Ingress | ![ingress](docs/screenshots/kubectl-get-ingress.PNG) |
| NetworkPolicy blocking and allowing traffic | ![network policy](docs/screenshots/network-policy-test.PNG) |
| The shop open in the browser | ![shop](docs/screenshots/shop-browser.PNG) |

---

## 12. Design Decisions and Limitations

- **Reduced shop.** Only four services plus Redis are deployed, as the brief specifies. Pages that need the recommendation, checkout or ad services show errors by design.
- **Placeholder addresses.** The `frontend` panics if a service-address variable is empty, so the `ConfigMap` holds placeholders for the services that are not deployed.
- **Built-in Jenkins node.** The pipelines run on the Jenkins server itself because the environment is a single machine, and the brief asks to install the pipeline tools on the Jenkins server. In a larger setup, builds would run on dedicated agents.
- **Manifest image tag.** The manifests in Git reference an initial tag (`v0`). The pipeline rolls the real short-SHA tag out with `kubectl set image`, so a manual `kubectl apply` of the manifests would roll the image back to `v0`.
- **Public registry repositories.** Docker Hub repositories are public, so Minikube pulls the images without an `imagePullSecret`.
- **Unit tests.**: the upstream `currencyservice` has no tests, so a small test was added to make `npm test` pass.
- **Rollback.** 

---

## 13. Author

**Mohammed Hamdy**
DevOps / Cloud Engineer
GitHub: [@mohammedhamdy102003](https://github.com/mohammedhamdy102003)
LinkedIn: [mohamed-hamdy-384714316](https://www.linkedin.com/in/mohamed-hamdy-384714316)

---

*Application code: [GoogleCloudPlatform/microservices-demo](https://github.com/GoogleCloudPlatform/microservices-demo) (Apache License 2.0).*
