from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
from typing import List
import boto3
from datetime import datetime
import uuid
import httpx

app = FastAPI(title="Comments Service", version="1.0.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# DynamoDB 설정
dynamodb = boto3.resource('dynamodb', region_name='ap-northeast-2')
comments_table = dynamodb.Table('comments')

# Posts 서비스 URL (환경변수로 설정 가능)
POSTS_SERVICE_URL = "http://posts-service:8000"

class CommentCreate(BaseModel):
    post_id: str
    content: str
    author: str

class CommentResponse(BaseModel):
    id: str
    post_id: str
    content: str
    author: str
    created_at: str
    updated_at: str

@app.get("/health")
async def health_check():
    return {"status": "healthy", "service": "comments-service"}

async def verify_post_exists(post_id: str):
    """게시글 존재 여부 확인"""
    try:
        async with httpx.AsyncClient() as client:
            response = await client.get(f"{POSTS_SERVICE_URL}/posts/{post_id}")
            return response.status_code == 200
    except:
        return False

@app.post("/comments", response_model=CommentResponse)
async def create_comment(comment: CommentCreate):
    # 게시글 존재 여부 확인
    if not await verify_post_exists(comment.post_id):
        raise HTTPException(status_code=404, detail="Post not found")
    
    comment_id = str(uuid.uuid4())
    timestamp = datetime.utcnow().isoformat()
    
    item = {
        'id': comment_id,
        'post_id': comment.post_id,
        'content': comment.content,
        'author': comment.author,
        'created_at': timestamp,
        'updated_at': timestamp
    }
    
    try:
        comments_table.put_item(Item=item)
        return CommentResponse(**item)
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/comments/post/{post_id}", response_model=List[CommentResponse])
async def get_comments_by_post(post_id: str):
    try:
        response = comments_table.scan(
            FilterExpression='post_id = :post_id',
            ExpressionAttributeValues={':post_id': post_id}
        )
        comments = response.get('Items', [])
        return [CommentResponse(**comment) for comment in comments]
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/comments/{comment_id}", response_model=CommentResponse)
async def get_comment(comment_id: str):
    try:
        response = comments_table.get_item(Key={'id': comment_id})
        if 'Item' not in response:
            raise HTTPException(status_code=404, detail="Comment not found")
        return CommentResponse(**response['Item'])
    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.put("/comments/{comment_id}", response_model=CommentResponse)
async def update_comment(comment_id: str, comment: CommentCreate):
    timestamp = datetime.utcnow().isoformat()
    
    try:
        response = comments_table.update_item(
            Key={'id': comment_id},
            UpdateExpression='SET content = :content, author = :author, updated_at = :updated_at',
            ExpressionAttributeValues={
                ':content': comment.content,
                ':author': comment.author,
                ':updated_at': timestamp
            },
            ReturnValues='ALL_NEW'
        )
        return CommentResponse(**response['Attributes'])
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.delete("/comments/{comment_id}")
async def delete_comment(comment_id: str):
    try:
        comments_table.delete_item(Key={'id': comment_id})
        return {"message": "Comment deleted successfully"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000)