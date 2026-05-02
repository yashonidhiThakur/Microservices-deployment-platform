from fastapi import FastAPI, HTTPException, Header, Depends
from pydantic import BaseModel
import sqlite3
import uuid
import datetime
import os

app = FastAPI()

# Calculate relative path to db based on deployment (local vs docker)
DB_PATH = os.getenv("DB_PATH", "db/app.db")

class LoginRequest(BaseModel):
    username: str
    password: str

class LogoutRequest(BaseModel):
    token: str

def get_db():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    try:
        yield conn
    finally:
        conn.close()

@app.post("/auth/login")
def login(req: LoginRequest, db: sqlite3.Connection = Depends(get_db)):
    cursor = db.cursor()
    cursor.execute("SELECT id, username FROM users WHERE username = ? AND password = ?", (req.username, req.password))
    user = cursor.fetchone()
    
    if not user:
        raise HTTPException(status_code=401, detail="Invalid credentials")
    
    token = str(uuid.uuid4())
    created_at = datetime.datetime.now().isoformat()
    
    cursor.execute("INSERT INTO sessions (token, user_id, created_at) VALUES (?, ?, ?)", 
                   (token, user['id'], created_at))
    db.commit()
    
    return {"token": token, "user_id": user['id'], "username": user['username']}

@app.post("/auth/logout")
def logout(req: LogoutRequest, db: sqlite3.Connection = Depends(get_db)):
    cursor = db.cursor()
    cursor.execute("DELETE FROM sessions WHERE token = ?", (req.token,))
    db.commit()
    return {"success": True}

@app.get("/auth/me")
def get_me(token: str = Header(None), db: sqlite3.Connection = Depends(get_db)):
    if not token:
        raise HTTPException(status_code=401, detail="Missing token")
        
    cursor = db.cursor()
    cursor.execute('''
        SELECT u.id, u.username, u.wallet_balance 
        FROM sessions s 
        JOIN users u ON s.user_id = u.id 
        WHERE s.token = ?
    ''', (token,))
    user = cursor.fetchone()
    
    if not user:
        raise HTTPException(status_code=401, detail="Invalid token")
        
    return {
        "user_id": user['id'], 
        "username": user['username'], 
        "wallet_balance": user['wallet_balance']
    }

@app.get("/health")
def health():
    return {"status": "ok"}
