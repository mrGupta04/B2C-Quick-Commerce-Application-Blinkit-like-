# B2C Quick Commerce Application (Blinkit-like)

This repository contains a minimal but functional quick-commerce system built with:
- Backend: Python + FastAPI (microservices)
- Frontend: Flutter
- Database: MongoDB
- Containerization: Docker
- Orchestration: Kubernetes manifests

## Architecture Overview

Backend is split into exactly 4 independent microservices:

1. **User Service**
   - Registration, login, profile
   - JWT-based auth for frontend-facing protected APIs

2. **Product Catalog Service**
   - Product listing, product details, categories
   - Auto-seeds sample products on startup if collection is empty

3. **Cart and Order Service**
   - Add/remove cart items
   - View cart
   - Create order from cart
   - View order history

4. **Delivery and Order Status Service**
   - Order status tracking lifecycle
   - Manual status progression

All services:
- Run independently
- Have dedicated Dockerfiles
- Use separate MongoDB collections
- Expose REST APIs with JSON
- Can be deployed independently

## Folder Structure

- `services/user-service`
- `services/catalog-service`
- `services/cart-order-service`
- `services/delivery-service`
- `flutter-app`
- `k8s`
- `docker-compose.yml`

## API List

### User Service (port 8001)
- `POST /register`
- `POST /login`
- `GET /profile` (auth)

Sample register payload:
```json
{
  "name": "Aditya",
  "email": "aditya@example.com",
  "password": "pass123",
  "otp": "1234"
}
```

### Catalog Service (port 8002)
- `GET /products`
- `GET /products/{product_id}`
- `GET /categories`

### Cart & Order Service (port 8003)
- `POST /cart/add` (auth)
- `POST /cart/remove` (auth)
- `GET /cart` (auth)
- `POST /order/create` (auth)
- `GET /orders` (auth)

### Delivery Service (port 8004)
- `GET /order/{order_id}/status`
- `POST /order/{order_id}/update-status`

Status flow:
- `PLACED`
- `PACKED`
- `OUT_FOR_DELIVERY`
- `DELIVERED`

## Local Run - Docker Compose (Recommended)

From repo root:

```bash
docker compose up --build
```

Services:
- User: `http://localhost:8001`
- Catalog: `http://localhost:8002`
- Cart/Order: `http://localhost:8003`
- Delivery: `http://localhost:8004`
- MongoDB: `localhost:27017`

## Flutter App Setup

Path: `flutter-app`

If this folder was not initialized with `flutter create`, run once:

```bash
cd flutter-app
flutter create .
```

Then:

```bash
flutter pub get
flutter run --dart-define=API_HOST=10.0.2.2
```

Notes:
- Use `10.0.2.2` for Android emulator.
- Use `localhost` for iOS simulator/web desktop if applicable.

## Kubernetes (Local minikube/kind)

### 1) Build images in your local cluster context
Example with minikube:

```bash
minikube image build -t user-service:latest ./services/user-service
minikube image build -t catalog-service:latest ./services/catalog-service
minikube image build -t cart-order-service:latest ./services/cart-order-service
minikube image build -t delivery-service:latest ./services/delivery-service
```

### 2) Apply manifests

```bash
kubectl apply -f k8s/mongodb.yaml
kubectl apply -f k8s/user-service.yaml
kubectl apply -f k8s/catalog-service.yaml
kubectl apply -f k8s/delivery-service.yaml
kubectl apply -f k8s/cart-order-service.yaml
```

### 3) Expose services locally (example)

```bash
kubectl port-forward svc/user-service 8001:8000
kubectl port-forward svc/catalog-service 8002:8000
kubectl port-forward svc/cart-order-service 8003:8000
kubectl port-forward svc/delivery-service 8004:8000
```

## Assumptions Made

- Simple token auth is enough; JWT secret is shared between user and cart-order service.
- OTP is hardcoded to `1234` as requested.
- Internal service communication is trusted.
- Single MongoDB instance is used with separate collections per service.
- Payment flow is out of scope.

## Known Limitations

- No API gateway.
- No centralized logging/monitoring.
- Basic validation and error handling only.
- No role-based access or refresh tokens.
- Delivery simulation is manual by default.

## End-to-End Flow

1. Sign up or login
2. Browse categories/products
3. Open product detail and add to cart
4. View cart and place order
5. Track order status and progress status manually

## Transparency (AI / Vibe Coding)

AI-assisted tools used:
- GitHub Copilot (GPT-5.3-Codex): scaffolded backend microservices, Docker/K8s manifests, Flutter screen and API integration skeleton, and README baseline.

Manually customized/validated:
- API paths, payload alignment, service responsibilities, environment variables, and folder organization to match assignment requirements.
