#!/usr/bin/env bash
# ============================================================
# 部署后自动验证（Linux / macOS）
# 用法：chmod +x scripts/deploy-verify.sh; ./scripts/deploy-verify.sh
# ============================================================
set -u
BASE_URL="${1:-http://localhost:8080/library}"
TIMEOUT="${2:-120}"

echo "============================================================"
echo " Library Web —— 部署验证"
echo " Base URL: $BASE_URL"
echo "============================================================"

GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[0;33m'; CYAN='\033[0;36m'; NC='\033[0m'

test_endpoint() {
    local url="$1" expect="$2" keyword="${3:-}"
    local body code
    body=$(curl -sL -o /dev/null -w '%{http_code}' "$url" 2>/dev/null)
    code=$(curl -s -w '%{http_code}' -o /dev/null "$url" 2>/dev/null)
    if [ "$code" = "$expect" ]; then
        if [ -z "$keyword" ] || curl -s "$url" 2>/dev/null | grep -qF "$keyword"; then
            echo -e "  ${GREEN}✅${NC} $url  [$code]"
            return 0
        fi
    fi
    echo -e "  ${RED}❌${NC} $url  status=$code expect=$expect"
    return 1
}

echo -e "${CYAN}⏳ 等待应用就绪（超时 ${TIMEOUT}s）...${NC}"
elapsed=0
while [ $elapsed -lt $TIMEOUT ]; do
    code=$(curl -s -o /dev/null -w '%{http_code}' "$BASE_URL/health" 2>/dev/null || echo 000)
    if [ "$code" = "200" ]; then
        echo -e "  ${GREEN}✅${NC} $BASE_URL/health  已就绪（耗时 ${elapsed}s）"
        break
    fi
    sleep 3; elapsed=$((elapsed + 3))
done
[ $elapsed -ge $TIMEOUT ] && { echo -e "  ${RED}❌ 超时${NC}"; exit 1; }

echo -e "\n${CYAN}🔍 健康检查${NC}"
test_endpoint "$BASE_URL/health" 200 "status=UP"

echo -e "\n${CYAN}🔍 欢迎页${NC}"
test_endpoint "$BASE_URL/" 200 "图书管理系统"

echo -e "\n${CYAN}🔍 未登录拦截${NC}"
code=$(curl -s -o /dev/null -w '%{http_code}' "$BASE_URL/book" 2>/dev/null)
[ "$code" = "302" ] && echo -e "  ${GREEN}✅${NC} /book → 302 跳 /login" || echo -e "  ${RED}❌${NC} 预期 302，却 $code"

echo -e "\n${CYAN}🔍 登录页${NC}"
test_endpoint "$BASE_URL/login" 200 "管理员登录"

echo -e "\n${CYAN}🔍 登录流程 (admin / 123456)${NC}"
# -c cookies.txt 保存 session，然后再访问业务页
curl -s -c /tmp/library_cookies.txt -b /tmp/library_cookies.txt \
  -X POST "$BASE_URL/login" \
  -d "username=admin&password=123456" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -o /tmp/library_post_resp.html -w '%{http_code}\n'
if grep -q "系统管理员\|你好" /tmp/library_post_resp.html; then
    echo -e "  ${GREEN}✅${NC} 登录成功"
    echo -e "\n${CYAN}🔍 登录后业务页${NC}"
    curl -s -b /tmp/library_cookies.txt "$BASE_URL/book" | grep -q "图书管理" && echo -e "  ${GREEN}✅${NC} /book" || echo -e "  ${RED}❌${NC} /book"
    curl -s -b /tmp/library_cookies.txt "$BASE_URL/reader" | grep -q "读者管理" && echo -e "  ${GREEN}✅${NC} /reader" || echo -e "  ${RED}❌${NC} /reader"
    curl -s -b /tmp/library_cookies.txt "$BASE_URL/borrow" | grep -q "借阅" && echo -e "  ${GREEN}✅${NC} /borrow" || echo -e "  ${RED}❌${NC} /borrow"
else
    echo -e "  ${RED}❌${NC} 登录失败"
    head -c 300 /tmp/library_post_resp.html; echo
fi
rm -f /tmp/library_cookies.txt /tmp/library_post_resp.html

echo "============================================================"
echo " 完成。"
echo "============================================================"
