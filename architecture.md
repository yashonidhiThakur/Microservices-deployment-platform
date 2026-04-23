# Microservices Architecture & File Tracking

This document explains the purpose of each file and folder in the microservices project, reflecting the transitions from Phase 1 to Phase 3.

## Directory Structure

```
/
├── .env                         # Environment variables for service URLs and configs
├── requirements.txt             # Python dependencies
├── architecture.md              # This document, tracking file responsibilities
├── docker-compose.yml           # Orchestrates all microservices, RabbitMQ, and Redis
├── init_db.py                   # Script to initialize the Auth service SQLite database
│
├── api_gateway/                 # The single entry point for the frontend UI and routing
│   ├── Dockerfile               # Builds the API Gateway container
│   ├── main.py                  # FastAPI app running on port 8000. Routes to all services and checks tokens.
│   └── static/
│       └── index.html           # The frontend UI (served by the gateway)
│
├── auth_service/                # Manages user accounts and authentication
│   ├── Dockerfile               # Builds the Auth Service container
│   └── main.py                  # FastAPI app running on port 8003. Uses SQLite (db/app.db).
│
├── cart_service/                # Manages user shopping carts
│   ├── Dockerfile               # Builds the Cart Service container
│   └── main.py                  # FastAPI app running on port 8004. Uses Redis to store cart state.
│
├── payment_service/             # Handles checkout and payment processing
│   ├── Dockerfile               # Builds the Payment Service container
│   └── main.py                  # FastAPI app running on port 8005. Performs atomic operations on Auth and Inventory DBs.
│
├── inventory_service/           # Manages stock counts
│   ├── Dockerfile               # Builds the Inventory Service container (reused for HTTP server and Consumer)
│   ├── main.py                  # FastAPI app running on port 8002. Serves current inventory state.
│   ├── db.py                    # SQLite database initialization and connection for inventory.db.
│   └── consumer.py              # Long-running RabbitMQ consumer. Listens for 'order.paid' and emits 'inventory.depleted'.
│
├── order_service/               # Legacy order service (Phase 1)
│   ├── Dockerfile
│   └── main.py                  # Phased out/legacy FastAPI app running on port 8001.
│
└── db/                          # Shared directory for SQLite databases
    └── app.db                   # Stores users, balances, and sessions (initialized by init_db.py)
```

## How It Works (Phase 3 Architecture)

1. **API Gateway (`api_gateway/main.py`)**: 
   - Acts as the single entry point.
   - Exposes `GET /` to serve the `index.html` frontend UI.
   - Exposes `/auth`, `/cart`, `/payment`, and `/inventory` routes which forward requests to their respective backend services.
   - Implements a middleware that intercepts requests to `/cart` and `/payment`, validating the `token` header with the `auth_service` and attaching the `user_id` to the request before forwarding.

2. **Auth Service (`auth_service/main.py`)**:
   - Manages user accounts, authentication tokens, and wallet balances using a shared SQLite database (`db/app.db`).
   - Validates tokens for the API Gateway middleware.

3. **Cart Service (`cart_service/main.py`)**:
   - Manages user shopping carts using a **Redis** cache.
   - Provides endpoints to add, remove, and clear items.
   - When viewing the cart, it queries the `inventory_service` to enrich the response with current item prices and stock availability.

4. **Payment Service (`payment_service/main.py`)**:
   - Handles the complex checkout transaction.
   - When a user checks out, it performs **atomic database operations**:
     - Reserves stock in the `inventory.db` (which is shared via a volume).
     - Deducts the total cost from the user's wallet in the `app.db` (shared via a volume).
   - If both succeed, it commits the transactions (deducting final stock), clears the user's cart via the `cart_service`, and publishes an `order.paid` event to RabbitMQ for each item.
   - If any step fails (e.g., insufficient stock or funds), it rolls back the transactions.

5. **Inventory Service (`inventory_service/main.py` & `consumer.py`)**:
   - Now backed by a SQLite database (`inventory.db`) to track stock, prices, and reservations.
   - `main.py`: Exposes HTTP endpoints to fetch available stock (accounting for reservations).
   - `consumer.py`: A RabbitMQ consumer that listens to `order.paid` events. It checks if the purchased item's stock is depleted and, if so, publishes an `inventory.depleted` event.

## Container Orchestration (Docker Compose)

The entire application runs via `docker-compose.yml`, which provisions:
- **RabbitMQ**: Message broker for asynchronous event-driven communication.
- **Redis**: In-memory cache for shopping carts.
- **Core Microservices**: API Gateway, Auth, Cart, Payment, Inventory, and Order (legacy).
- **Inventory Consumer**: A standalone worker container running `consumer.py`.

### Volumes
To allow services to access required data, Docker volumes are used:
- The `./db` directory is mounted into `auth-service` and `payment-service` so both can interact with `app.db`.
- The `./inventory_service` directory is mounted into `inventory-service`, `inventory-consumer`, and `payment-service` so they can all interact with `inventory.db`.

## Running Everything Locally

To run the application with the new containerized microservices:

1. First, initialize the database (only needed once):
   ```bash
   python init_db.py
   ```

2. Spin up the entire infrastructure using Docker Compose:
   ```bash
   docker-compose up --build
   ```

3. Access the web interface at:
   [http://localhost:8000](http://localhost:8000)

*The frontend UI requires login. You can use the seeded users defined in `init_db.py` (e.g., username: `nir`, password: `password123`).*
