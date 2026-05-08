# Microservices E-Commerce Platform

This project is a scalable, containerized e-commerce backend built with Python (FastAPI), RabbitMQ, Redis, and SQLite, fully orchestrated using Kubernetes.

## 🚀 How to Start the Project

To start the entire microservices architecture locally using Minikube:

1. **Start your local cluster:**
   ```powershell
   minikube start
   ```

2. **Deploy the infrastructure and services:**
   ```powershell
   kubectl apply -R -f k8s/
   ```

3. **Verify everything is running:**
   ```powershell
   kubectl get pods
   ```
   *(Wait until all pods show as `Running`)*

4. **Access the Web Application:**
   ```powershell
   minikube service gateway-service
   ```
   This command will automatically open your web browser to the API Gateway's frontend interface.

---

## 🔄 How to Deploy Code Changes

If you modify the Python code or HTML frontend, follow these steps to deploy your changes to the cluster:

1. **Push your code to GitHub:**
   ```powershell
   git add .
   git commit -m "Describe your changes"
   git push origin main
   ```

2. **Wait for the CI Pipeline:**
   Go to your GitHub Repository -> **Actions** tab. Wait 3-5 minutes for the pipeline to finish building and pushing the new `:latest` Docker images to Docker Hub.

3. **Restart your Kubernetes Deployments:**
   Force Kubernetes to pull the newly built images by restarting all deployments:
   ```powershell
   kubectl rollout restart deployment api-gateway auth-service cart-service payment-service inventory-service inventory-consumer
   ```
   *Note: Because the images use the `:latest` tag, Kubernetes will automatically fetch your fresh images from Docker Hub as the pods restart.*

---

## 🏗️ Project Phases Explanation

This project was built iteratively across several distinct phases to ensure scalability, resilience, and automation.

### Phase 1: Microservices Architecture & Containerization
The foundational phase where the original monolith was broken down into distinct, independent microservices:
*   **API Gateway:** The central entry point and frontend host.
*   **Auth Service:** Handles user registration, login, and JWT token management.
*   **Cart Service:** Manages user shopping carts.
*   **Payment Service:** Handles user wallets and checkout processes.
*   **Inventory Service & Consumer:** Manages product stock and asynchronously processes orders via message queues.
All services were Dockerized and initially orchestrated using `docker-compose` alongside RabbitMQ and Redis.

### Phase 1.1: Kubernetes Migration
The transition from simple Docker containers to a robust Kubernetes ecosystem. We created declarative YAML manifests (`deployment.yml`, `service.yml`, `pvc.yml`, `configmap.yml`) for every microservice, allowing the entire application to be deployed seamlessly onto a Minikube cluster.

### Phase 2: System Resilience (Health Checks)
To ensure high availability, we implemented robust health monitoring:
*   **Application Level:** Created HTTP `/health` endpoints in all FastAPI services.
*   **Infrastructure Level:** Configured Kubernetes **Liveness Probes** (to restart crashed pods) and **Readiness Probes** (to stop sending traffic to pods that are busy or booting up).

### Phase 3b: Continuous Integration (CI/CD)
We automated the build and distribution process using GitHub Actions. The `.github/workflows/ci.yml` pipeline listens for any pushes to the `main` branch. When triggered, it automatically builds the Docker images for all 6 microservices and pushes them securely to Docker Hub. This eliminates the need for manual image building.

### Phase 4: Advanced Deployments
The final phase focused on deployment strategies. While initially exploring complex Blue-Green deployment strategies, the architecture was ultimately streamlined into standard Kubernetes **Rolling Updates**. This provides zero-downtime deployments natively within Kubernetes, significantly reducing architectural complexity and script maintenance while achieving the same goal of seamless user updates.
