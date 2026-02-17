from datetime import datetime, timezone
import os
import uuid
from typing import Optional

import httpx
from fastapi import Depends, FastAPI, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from jose import JWTError, jwt
from motor.motor_asyncio import AsyncIOMotorClient
from pydantic import BaseModel


app = FastAPI(title="Cart and Order Service", version="1.0.0")

MONGO_URI = os.getenv("MONGO_URI", "mongodb://localhost:27017")
MONGO_DB = os.getenv("MONGO_DB", "quick_commerce")
CART_COLLECTION = os.getenv("CART_COLLECTION", "cart_items")
ORDERS_COLLECTION = os.getenv("ORDERS_COLLECTION", "orders")
JWT_SECRET = os.getenv("JWT_SECRET", "supersecretkey")
JWT_ALGORITHM = "HS256"
CATALOG_SERVICE_URL = os.getenv("CATALOG_SERVICE_URL", "http://catalog-service:8000")
DELIVERY_SERVICE_URL = os.getenv("DELIVERY_SERVICE_URL", "http://delivery-service:8000")

client = AsyncIOMotorClient(MONGO_URI)
db = client[MONGO_DB]
cart_col = db[CART_COLLECTION]
orders_col = db[ORDERS_COLLECTION]

bearer_scheme = HTTPBearer(auto_error=False)


class CartChangeRequest(BaseModel):
    product_id: str
    quantity: int = 1


async def get_current_user_id(
    credentials: Optional[HTTPAuthorizationCredentials] = Depends(bearer_scheme),
):
    if not credentials:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Missing token")

    token = credentials.credentials
    try:
        payload = jwt.decode(token, JWT_SECRET, algorithms=[JWT_ALGORITHM])
        user_id = payload.get("sub")
    except JWTError:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token")

    if not user_id:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token")
    return user_id


async def fetch_product(product_id: str):
    async with httpx.AsyncClient(timeout=10.0) as client_http:
        response = await client_http.get(f"{CATALOG_SERVICE_URL}/products/{product_id}")
    if response.status_code != 200:
        raise HTTPException(status_code=404, detail="Product not found")
    return response.json()


@app.get("/health")
async def health():
    return {"status": "ok"}


@app.post("/cart/add")
async def add_to_cart(payload: CartChangeRequest, user_id: str = Depends(get_current_user_id)):
    if payload.quantity <= 0:
        raise HTTPException(status_code=400, detail="Quantity must be positive")

    product = await fetch_product(payload.product_id)
    if not product.get("available", False):
        raise HTTPException(status_code=400, detail="Product unavailable")

    existing = await cart_col.find_one({"user_id": user_id, "product_id": payload.product_id})
    if existing:
        await cart_col.update_one(
            {"_id": existing["_id"]},
            {"$set": {"quantity": existing["quantity"] + payload.quantity, "updated_at": datetime.now(timezone.utc)}},
        )
    else:
        await cart_col.insert_one(
            {
                "_id": uuid.uuid4().hex,
                "user_id": user_id,
                "product_id": payload.product_id,
                "quantity": payload.quantity,
                "created_at": datetime.now(timezone.utc),
                "updated_at": datetime.now(timezone.utc),
            }
        )
    return {"message": "Added to cart"}


@app.post("/cart/remove")
async def remove_from_cart(payload: CartChangeRequest, user_id: str = Depends(get_current_user_id)):
    existing = await cart_col.find_one({"user_id": user_id, "product_id": payload.product_id})
    if not existing:
        return {"message": "Item not present"}

    remove_qty = payload.quantity if payload.quantity > 0 else 1
    new_qty = existing["quantity"] - remove_qty
    if new_qty <= 0:
        await cart_col.delete_one({"_id": existing["_id"]})
    else:
        await cart_col.update_one(
            {"_id": existing["_id"]},
            {"$set": {"quantity": new_qty, "updated_at": datetime.now(timezone.utc)}},
        )
    return {"message": "Cart updated"}


@app.get("/cart")
async def get_cart(user_id: str = Depends(get_current_user_id)):
    cursor = cart_col.find({"user_id": user_id})
    items = []
    total = 0.0

    async for item in cursor:
        product = await fetch_product(item["product_id"])
        line_total = product["price"] * item["quantity"]
        total += line_total
        items.append(
            {
                "product_id": item["product_id"],
                "quantity": item["quantity"],
                "name": product["name"],
                "price": product["price"],
                "line_total": line_total,
            }
        )

    return {"items": items, "total": round(total, 2)}


@app.post("/order/create")
async def create_order(user_id: str = Depends(get_current_user_id)):
    cart_items = []
    cursor = cart_col.find({"user_id": user_id})
    async for item in cursor:
        cart_items.append(item)

    if not cart_items:
        raise HTTPException(status_code=400, detail="Cart is empty")

    order_items = []
    total = 0.0
    for item in cart_items:
        product = await fetch_product(item["product_id"])
        line_total = product["price"] * item["quantity"]
        total += line_total
        order_items.append(
            {
                "product_id": item["product_id"],
                "quantity": item["quantity"],
                "name": product["name"],
                "price": product["price"],
                "line_total": line_total,
            }
        )

    order_id = uuid.uuid4().hex
    order_ref_id = f"ORD-{uuid.uuid4().hex[:8].upper()}"
    now = datetime.now(timezone.utc)
    order_doc = {
        "_id": order_id,
        "user_id": user_id,
        "items": order_items,
        "order_total": round(total, 2),
        "order_timestamp": now,
        "order_reference_id": order_ref_id,
    }
    await orders_col.insert_one(order_doc)
    await cart_col.delete_many({"user_id": user_id})

    async with httpx.AsyncClient(timeout=10.0) as client_http:
        await client_http.post(
            f"{DELIVERY_SERVICE_URL}/order/{order_id}/update-status",
            json={"status": "PLACED"},
        )

    return {
        "order_id": order_id,
        "order_reference_id": order_ref_id,
        "order_total": round(total, 2),
        "order_timestamp": now,
    }


@app.get("/orders")
async def list_orders(user_id: str = Depends(get_current_user_id)):
    cursor = orders_col.find({"user_id": user_id}).sort("order_timestamp", -1)
    orders = []
    async for order in cursor:
        orders.append(
            {
                "order_id": order["_id"],
                "order_reference_id": order["order_reference_id"],
                "order_total": order["order_total"],
                "order_timestamp": order["order_timestamp"],
                "items": order["items"],
            }
        )
    return orders
