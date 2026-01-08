#!/usr/bin/env python3
"""
게시판 API 테스트 스크립트
"""
import requests
import json
import sys

def test_posts_service(base_url):
    """게시판 서비스 테스트"""
    print("=== 게시판 서비스 테스트 ===")
    
    # 헬스 체크
    response = requests.get(f"{base_url}/health")
    print(f"헬스 체크: {response.status_code} - {response.json()}")
    
    # 게시글 생성
    post_data = {
        "title": "테스트 게시글",
        "content": "이것은 테스트 게시글입니다.",
        "author": "테스터"
    }
    response = requests.post(f"{base_url}/posts", json=post_data)
    print(f"게시글 생성: {response.status_code}")
    if response.status_code == 200:
        post = response.json()
        print(f"생성된 게시글 ID: {post['id']}")
        return post['id']
    return None

def test_comments_service(base_url, post_id):
    """댓글 서비스 테스트"""
    print("\n=== 댓글 서비스 테스트 ===")
    
    # 헬스 체크
    response = requests.get(f"{base_url}/health")
    print(f"헬스 체크: {response.status_code} - {response.json()}")
    
    if not post_id:
        print("게시글 ID가 없어서 댓글 테스트를 건너뜁니다.")
        return
    
    # 댓글 생성
    comment_data = {
        "post_id": post_id,
        "content": "좋은 글이네요!",
        "author": "댓글러"
    }
    response = requests.post(f"{base_url}/comments", json=comment_data)
    print(f"댓글 생성: {response.status_code}")
    if response.status_code == 200:
        comment = response.json()
        print(f"생성된 댓글 ID: {comment['id']}")
    
    # 게시글별 댓글 조회
    response = requests.get(f"{base_url}/comments/post/{post_id}")
    print(f"댓글 조회: {response.status_code}")
    if response.status_code == 200:
        comments = response.json()
        print(f"댓글 수: {len(comments)}")

def main():
    if len(sys.argv) != 2:
        print("사용법: python test_api.py <ALB_DNS_NAME>")
        print("예시: python test_api.py board-alb-123456789.ap-northeast-2.elb.amazonaws.com")
        sys.exit(1)
    
    alb_dns = sys.argv[1]
    posts_url = f"http://{alb_dns}"
    comments_url = f"http://{alb_dns}"
    
    try:
        post_id = test_posts_service(posts_url)
        test_comments_service(comments_url, post_id)
        print("\n테스트 완료!")
    except requests.exceptions.RequestException as e:
        print(f"API 테스트 중 오류 발생: {e}")
        print("서비스가 아직 시작되지 않았을 수 있습니다. 몇 분 후 다시 시도해주세요.")

if __name__ == "__main__":
    main()