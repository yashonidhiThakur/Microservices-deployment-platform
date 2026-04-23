import os
import json
import pika
from fastapi import FastAPI
from pydantic import BaseModel
from dotenv import load_dotenv

load_dotenv()

app = FastAPI(title="Order Service")

RABBITMQ_HOST = os.getenv("RABBITMQ_HOST", "localhost")

class Order(BaseModel):
    item: str
    quantity: int

def publish_order_paid(order: dict):
    # Connect to RabbitMQ
    connection = pika.BlockingConnection(pika.ConnectionParameters(host=RABBITMQ_HOST))
    channel = connection.channel()
    
    # Declare a fanout exchange
    channel.exchange_declare(exchange='orders', exchange_type='fanout')
    
    # Publish message
    message = json.dumps(order)
    channel.basic_publish(exchange='orders', routing_key='', body=message)
    print(f" [x] Sent order.paid event: {message}")
    
    connection.close()

@app.post("/orders")
async def create_order(order: Order):
    order_dict = order.dict()
    order_dict["status"] = "paid"
    
    # Announce to the rest of the system that the order was paid
    publish_order_paid(order_dict)
    
    return {"message": "Order placed successfully", "order": order_dict}
