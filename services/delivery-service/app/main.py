from datetime import datetime, timezone
import os

from fastapi import FastAPI, HTTPException
from motor.motor_asyncio import AsyncIOMotorClient
from pydantic import BaseModel


app = FastAPI(title="Delivery Service", version="1.0.0")

MONGO_URI = os.getenv("MONGO_URI", "mongodb://localhost:27017")
MONGO_DB = os.getenv("MONGO_DB", "quick_commerce")
DELIVERY_COLLECTION = os.getenv("DELIVERY_COLLECTION", "delivery_status")

VALID_FLOW = ["PLACED", "PACKED", "OUT_FOR_DELIVERY", "DELIVERED"]

client = AsyncIOMotorClient(MONGO_URI)
db = client[MONGO_DB]
delivery_col = db[DELIVERY_COLLECTION]


class StatusUpdateRequest(BaseModel):
    status: str


@app.get("/health")
async def health():
    return {"status": "ok"}


@app.get("/order/{order_id}/status")
async def get_order_status(order_id: str):
    status_doc = await delivery_col.find_one({"order_id": order_id})
    if not status_doc:
        raise HTTPException(status_code=404, detail="Order status not found")
    return {
        "order_id": status_doc["order_id"],
        "current_status": status_doc["current_status"],
        "last_updated": status_doc["last_updated"],
    }


@app.post("/order/{order_id}/update-status")
async def update_order_status(order_id: str, payload: StatusUpdateRequest):
    if payload.status not in VALID_FLOW:
        raise HTTPException(status_code=400, detail="Invalid status")

    existing = await delivery_col.find_one({"order_id": order_id})
    now = datetime.now(timezone.utc)

    if not existing:
        if payload.status != "PLACED":
            raise HTTPException(status_code=400, detail="Initial status must be PLACED")
        await delivery_col.insert_one(
            {
                "order_id": order_id,
                "current_status": payload.status,
                "last_updated": now,
            }
        )
    else:
        current_index = VALID_FLOW.index(existing["current_status"])
        new_index = VALID_FLOW.index(payload.status)
        if new_index < current_index:
            raise HTTPException(status_code=400, detail="Cannot move status backwards")
        await delivery_col.update_one(
            {"_id": existing["_id"]},
            {"$set": {"current_status": payload.status, "last_updated": now}},
        )

    return {"order_id": order_id, "status": payload.status, "last_updated": now}
