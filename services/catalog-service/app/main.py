from datetime import datetime, timezone
import os

from fastapi import FastAPI, HTTPException, Query
from motor.motor_asyncio import AsyncIOMotorClient


app = FastAPI(title="Catalog Service", version="1.0.0")

MONGO_URI = os.getenv("MONGO_URI", "mongodb://localhost:27017")
MONGO_DB = os.getenv("MONGO_DB", "quick_commerce")
PRODUCTS_COLLECTION = os.getenv("PRODUCTS_COLLECTION", "products")

client = AsyncIOMotorClient(MONGO_URI)
db = client[MONGO_DB]
products_col = db[PRODUCTS_COLLECTION]

SEED_PRODUCTS = [
    {
        "_id": "p1",
        "name": "Amul Toned Milk 1L",
        "description": "Fresh toned milk",
        "price": 64.0,
        "category": "Dairy",
        "image_url": "https://via.placeholder.com/150",
        "available": True,
        "created_at": datetime.now(timezone.utc),
    },
    {
        "_id": "p2",
        "name": "Banana (6 pcs)",
        "description": "Farm fresh bananas",
        "price": 45.0,
        "category": "Fruits",
        "image_url": "https://via.placeholder.com/150",
        "available": True,
        "created_at": datetime.now(timezone.utc),
    },
    {
        "_id": "p3",
        "name": "Aashirvaad Atta 5kg",
        "description": "Whole wheat flour",
        "price": 289.0,
        "category": "Staples",
        "image_url": "https://via.placeholder.com/150",
        "available": True,
        "created_at": datetime.now(timezone.utc),
    },
    {
        "_id": "p4",
        "name": "Lay's Classic Chips",
        "description": "Salted potato chips",
        "price": 20.0,
        "category": "Snacks",
        "image_url": "https://via.placeholder.com/150",
        "available": True,
        "created_at": datetime.now(timezone.utc),
    },
]


@app.on_event("startup")
async def seed_products_if_empty():
    count = await products_col.count_documents({})
    if count == 0:
        await products_col.insert_many(SEED_PRODUCTS)


@app.get("/health")
async def health():
    return {"status": "ok"}


@app.get("/products")
async def list_products(
    category: str | None = Query(default=None),
):
    query = {}
    if category:
        query["category"] = category

    cursor = products_col.find(query)
    products = []
    async for item in cursor:
        products.append(
            {
                "product_id": item["_id"],
                "name": item["name"],
                "description": item["description"],
                "price": item["price"],
                "category": item["category"],
                "image_url": item["image_url"],
                "available": item["available"],
            }
        )
    return products


@app.get("/products/{product_id}")
async def get_product(product_id: str):
    item = await products_col.find_one({"_id": product_id})
    if not item:
        raise HTTPException(status_code=404, detail="Product not found")
    return {
        "product_id": item["_id"],
        "name": item["name"],
        "description": item["description"],
        "price": item["price"],
        "category": item["category"],
        "image_url": item["image_url"],
        "available": item["available"],
    }


@app.get("/categories")
async def list_categories():
    categories = await products_col.distinct("category")
    return categories
