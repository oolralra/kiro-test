from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from typing import List, Optional
import boto3
from datetime import datetime
import uuid
import os

app = FastAPI(title="Posts Service", version="1.0.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# DynamoDB 설정
dynamodb = boto3.resource('dynamodb', region_name='ap-northeast-2')
posts_table = dynamodb.Table('posts')

class PostCreate(BaseModel):
    title: str
    content: str
    author: str

class PostResponse(BaseModel):
    id: str
    title: str
    content: str
    author: str
    created_at: str
    updated_at: str

@app.get("/health")
async def health_check():
    return {"status": "healthy", "service": "posts-service"}

@app.post("/posts", response_model=PostResponse)
async def create_post(post: PostCreate):
    post_id = str(uuid.uuid4())
    timestamp = datetime.utcnow().isoformat()
    
    item = {
        'id': post_id,
        'title': post.title,
        'content': post.content,
        'author': post.author,
        'created_at': timestamp,
        'updated_at': timestamp
    }
    
    try:
        posts_table.put_item(Item=item)
        return PostResponse(**item)
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/posts", response_model=List[PostResponse])
async def get_posts():
    try:
        response = posts_table.scan()
        posts = response.get('Items', [])
        return [PostResponse(**post) for post in posts]
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/posts/{post_id}", response_model=PostResponse)
async def get_post(post_id: str):
    try:
        response = posts_table.get_item(Key={'id': post_id})
        if 'Item' not in response:
            raise HTTPException(status_code=404, detail="Post not found")
        return PostResponse(**response['Item'])
    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.put("/posts/{post_id}", response_model=PostResponse)
async def update_post(post_id: str, post: PostCreate):
    timestamp = datetime.utcnow().isoformat()
    
    try:
        response = posts_table.update_item(
            Key={'id': post_id},
            UpdateExpression='SET title = :title, content = :content, author = :author, updated_at = :updated_at',
            ExpressionAttributeValues={
                ':title': post.title,
                ':content': post.content,
                ':author': post.author,
                ':updated_at': timestamp
            },
            ReturnValues='ALL_NEW'
        )
        return PostResponse(**response['Attributes'])
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.delete("/posts/{post_id}")
async def delete_post(post_id: str):
    try:
        posts_table.delete_item(Key={'id': post_id})
        return {"message": "Post deleted successfully"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000)