import os
import json
from fastapi import FastAPI

app = FastAPI(title="Inventory Service")

DB_FILE = os.path.join(os.path.dirname(__file__), "inventory.json")

def load_db():
    if not os.path.exists(DB_FILE):
        return {"laptop": 100, "mouse": 50, "keyboard": 30}
    with open(DB_FILE, "r") as f:
        return json.load(f)

@app.get("/inventory")
def get_inventory():
    return load_db()
