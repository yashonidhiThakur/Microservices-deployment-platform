FROM python:3.10-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# We copy the entire context so we have access to db folder if needed
# but better, we will mount it in docker-compose.
# We will just copy the auth_service
COPY auth_service/ /app/auth_service/

CMD ["uvicorn", "auth_service.main:app", "--host", "0.0.0.0", "--port", "8003"]
