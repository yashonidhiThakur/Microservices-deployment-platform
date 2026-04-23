FROM python:3.11-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY order_service /app/order_service
CMD ["uvicorn", "order_service.main:app", "--host", "0.0.0.0", "--port", "8001"]
