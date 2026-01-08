#!/bin/bash
yum update -y
yum install -y python3 python3-pip git

# Install Docker
yum install -y docker
systemctl start docker
systemctl enable docker
usermod -a -G docker ec2-user

# Clone application code (실제 환경에서는 CodeCommit, S3 등에서 가져오기)
mkdir -p /app/comments-service
cd /app/comments-service

# Create application files
cat > main.py << 'EOF'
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

# Posts 서비스 URL
POSTS_SERVICE_URL = "${posts_service_url}"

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
            response = await client.get(f"{POSTS_SERVICE_URL}/{post_id}")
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
EOF

cat > requirements.txt << 'EOF'
fastapi==0.104.1
uvicorn==0.24.0
boto3==1.34.0
pydantic==2.5.0
httpx==0.25.2
EOF

# Install Python dependencies
pip3 install -r requirements.txt

# Create systemd service
cat > /etc/systemd/system/comments-service.service << 'EOF'
[Unit]
Description=Comments Service
After=network.target

[Service]
Type=simple
User=ec2-user
WorkingDirectory=/app/comments-service
ExecStart=/usr/bin/python3 -m uvicorn main:app --host 0.0.0.0 --port 8000
Restart=always

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable comments-service
systemctl start comments-service