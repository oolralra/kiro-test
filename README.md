# 게시판 MSA 시스템

FastAPI와 DynamoDB를 사용한 마이크로서비스 아키텍처 게시판 시스템

## 서비스 구성
- **게시판 서비스** (posts-service): 게시글 CRUD
- **댓글 서비스** (comments-service): 댓글 CRUD

## 인프라
- AWS EC2 t3.small 인스턴스
- Application Load Balancer
- DynamoDB
- Default VPC 퍼블릭 서브넷

## 실행 방법
```bash
# 각 서비스 디렉토리에서
pip install -r requirements.txt
uvicorn main:app --host 0.0.0.0 --port 8000
```