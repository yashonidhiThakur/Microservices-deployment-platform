import os
import json
import pika
from dotenv import load_dotenv

load_dotenv()

RABBITMQ_HOST = os.getenv("RABBITMQ_HOST", "localhost")

# File-based mock database for inventory 
# Shared between consumer and main.py
DB_FILE = os.path.join(os.path.dirname(__file__), "inventory.json")

def load_db():
    if not os.path.exists(DB_FILE):
        return {"laptop": 100, "mouse": 50, "keyboard": 30}
    with open(DB_FILE, "r") as f:
        return json.load(f)

def save_db(data):
    with open(DB_FILE, "w") as f:
        json.dump(data, f)

def callback(ch, method, properties, body):
    order = json.loads(body)
    print(f" [x] Received order.paid event: {order}")
    
    item = order.get("item")
    quantity = order.get("quantity", 0)
    
    db = load_db()
    if item in db:
        db[item] -= quantity
        print(f" [✓] Decremented {item} by {quantity}. New stock: {db[item]}")
    else:
        print(f" [!] Item '{item}' not found in inventory.")
        
    save_db(db)

def start_consumer():
    load_db() # Init DB file
    
    connection = pika.BlockingConnection(pika.ConnectionParameters(host=RABBITMQ_HOST))
    channel = connection.channel()

    # Declare the same exchange
    channel.exchange_declare(exchange='orders', exchange_type='fanout')
    
    # Create a random queue and bind it to the exchange
    result = channel.queue_declare(queue='', exclusive=True)
    queue_name = result.method.queue

    channel.queue_bind(exchange='orders', queue=queue_name)

    print(' [*] Waiting for order.paid events. To exit press CTRL+C')

    channel.basic_consume(
        queue=queue_name, on_message_callback=callback, auto_ack=True)

    channel.start_consuming()

if __name__ == '__main__':
    try:
        start_consumer()
    except KeyboardInterrupt:
        print("Interrupted")
        try:
            import sys
            sys.exit(0)
        except SystemExit:
            os._exit(0)
