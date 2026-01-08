#!/bin/bash

echo "게시판 MSA 시스템 배포 스크립트"

# Terraform 초기화 및 배포
echo "1. Terraform 인프라 배포 중..."
cd infrastructure
terraform init
terraform plan
terraform apply -auto-approve

# ALB DNS 이름 가져오기
ALB_DNS=$(terraform output -raw alb_dns_name)
echo "ALB DNS: $ALB_DNS"

cd ..

echo "배포 완료!"
echo "게시판 API: http://$ALB_DNS/posts"
echo "댓글 API: http://$ALB_DNS/comments"
echo ""
echo "API 테스트 예시:"
echo "# 게시글 생성"
echo "curl -X POST http://$ALB_DNS/posts -H 'Content-Type: application/json' -d '{\"title\":\"첫 번째 게시글\",\"content\":\"안녕하세요!\",\"author\":\"홍길동\"}'"
echo ""
echo "# 게시글 목록 조회"
echo "curl http://$ALB_DNS/posts"
echo ""
echo "# 댓글 생성 (POST_ID는 위에서 생성된 게시글 ID로 변경)"
echo "curl -X POST http://$ALB_DNS/comments -H 'Content-Type: application/json' -d '{\"post_id\":\"POST_ID\",\"content\":\"좋은 글이네요!\",\"author\":\"김철수\"}'"