# Phase 1 Microservices Architecture & File Tracking

This document explains the purpose of each file and folder in the Phase 1 microservices project. 
It follows the architectural guidelines from the `phase 1 overview.txt` document.

## Directory Structure

```
/
├── .env                         # Environment variables for service URLs and configs (no hardcoding!)
├── requirements.txt             # Python dependencies (fastapi, uvicorn, pika, httpx, python-dotenv)
├── architecture.md              # This document, tracking file responsibilities
│
├── api_gateway/                 # The single entry point for the frontend UI and routing
│   ├── main.py                  # FastAPI app running on port 8000. Routes /api/orders and /api/inventory
│   └── static/
│       └── index.html           # The frontend UI (served by the gateway)
│
├── order_service/               # Handles incoming orders
│   └── main.py                  # FastAPI app running on port 8001. Publishes 'order.paid' to RabbitMQ
│
└── inventory_service/           # Manages stock counts
    ├── main.py                  # FastAPI app running on port 8002. Serves current inventory state.
    ├── consumer.py              # Long-running RabbitMQ consumer. Decrements stock when 'order.paid' is received.
    └── inventory.json           # A simple file-based database to share state between the consumer and the web server
```

## How It Works

1. **API Gateway (`api_gateway/main.py`)**: 
   - Acts as the single entry point.
   - Exposes `GET /` to serve the `index.html`.
   - Exposes `POST /api/orders` which forwards requests to the `order-service` using the `ORDER_SERVICE_URL` env variable.
   - Exposes `GET /api/inventory` which fetches current stock from the `inventory-service` using the `INVENTORY_SERVICE_URL` env variable.

2. **Order Service (`order_service/main.py`)**:
   - Accepts incoming order requests.
   - Doesn't touch inventory. It purely publishes an `order.paid` event to the RabbitMQ `orders` exchange and responds to the gateway.

3. **Inventory Service (`inventory_service/consumer.py` & `main.py`)**:
   - `consumer.py`: Listens to the RabbitMQ `orders` exchange. When a message arrives, it updates `inventory.json` by decrementing the appropriate stock count.
   - `main.py`: A small web server that exposes the current state of `inventory.json` via HTTP. *Note: The project overview mentioned inventory might not be a web server at all, but we provided this simple server so the API Gateway has a reliable way to fetch the updated stock numbers for the UI.*

## Running Everything Locally

You will need four separate terminal windows to run everything:

1. **Terminal 1 (API Gateway)**:
   ```bash
   uvicorn api_gateway.main:app --port 8000
   ```
2. **Terminal 2 (Order Service)**:
   ```bash
   uvicorn order_service.main:app --port 8001
   ```
3. **Terminal 3 (Inventory HTTP Server)**:
   ```bash
   uvicorn inventory_service.main:app --port 8002
   ```
4. **Terminal 4 (Inventory RabbitMQ Consumer)**:
   ```bash
   python inventory_service/consumer.py
   ```

*Ensure RabbitMQ is running on your machine (default port 5672) before starting the consumer or order service!*

## Version 2 (Dockerized Phase 2)
Changes made from Phase 1 to move to Phase 2, strictly following the "zero application code changes" rule:
- **`docker-compose.yml`**: Created in the root directory to orchestrate all services including a containerized `rabbitmq`.
- **`api_gateway/Dockerfile`**: Added to build the API Gateway container.
- **`order_service/Dockerfile`**: Added to build the Order Service container.
- **`inventory_service/Dockerfile`**: Added to build the Inventory Service (this single image is reused to spin up two separate containers: one for the HTTP server and one for the RabbitMQ consumer).
- **Environment Variable Swap**: Swapped `localhost` for Docker service names (`order-service`, `inventory-service`, `rabbitmq`) inside `docker-compose.yml`. Because we used `os.getenv()` everywhere in Phase 1, the app code didn't need to be touched.
- **Volume Sharing (`inventory_data`)**: Since the Inventory HTTP server and the Inventory Consumer run in different containers now, they need a way to share the `inventory.json` file. A Docker named volume `inventory_data` is mounted to `/app/inventory_service` in both containers, allowing them to share the file seamlessly.
- **Healthchecks**: Added a RabbitMQ healthcheck in `docker-compose.yml` to prevent consumer containers from crashing before RabbitMQ finishes booting up.
