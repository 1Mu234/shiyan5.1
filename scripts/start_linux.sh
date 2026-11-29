#!/usr/bin/env bash
# ============================================================
# 一键启动（Linux / macOS）—— 本地 Tomcat
# 步骤：打包 WAR → 找 Tomcat → 停旧进程 → 复制 WAR → 启动 → 浏览器打开
# ============================================================
set -e
TOMCAT_HOME="${TOMCAT_HOME:-${CATALINA_HOME:-}}"
PORT="${PORT:-8080}"

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

echo "============================================================"
echo " Library Web —— 一键启动 ($(uname -s))"
echo "============================================================"

# 1. Maven 打包
echo -e "\n📦 Maven 打包..."
mvn clean package -DskipTests -q
echo "  ✅ target/library.war"

# 2. 找 Tomcat
if [ -z "$TOMCAT_HOME" ]; then
    for d in /opt/tomcat /usr/local/tomcat /usr/local/apache-tomcat-9* /srv/tomcat; do
        [ -f "$d/bin/catalina.sh" ] && { TOMCAT_HOME="$d"; break; }
    done
fi
if [ -z "$TOMCAT_HOME" ] || [ ! -f "$TOMCAT_HOME/bin/catalina.sh" ]; then
    echo "❌ 找不到 Tomcat。请导出 TOMCAT_HOME 或 CATALINA_HOME"
    exit 1
fi
echo -e "\n🐱 Tomcat: $TOMCAT_HOME"

# 3. 停 Tomcat
if [ -f "$TOMCAT_HOME/bin/shutdown.sh" ]; then
    echo "⏹  停 Tomcat..."
    "$TOMCAT_HOME/bin/shutdown.sh" 2>/dev/null || true
    sleep 3
fi

# 4. 清理旧解压目录
WAR_NAME="library"
rm -rf "$TOMCAT_HOME/webapps/$WAR_NAME" "$TOMCAT_HOME/webapps/$WAR_NAME.war"

# 5. 复制 WAR
cp target/library.war "$TOMCAT_HOME/webapps/$WAR_NAME.war"
echo "  ✅ 复制 library.war → webapps/"

# 6. 启动
echo -e "\n🚀 启动 Tomcat..."
"$TOMCAT_HOME/bin/startup.sh"

echo -e "\n⏳ 等待应用就绪（最多 90s）..."
for i in $(seq 1 30); do
    sleep 3
    code=$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:$PORT/library/health" 2>/dev/null || echo 000)
    [ "$code" = "200" ] && { echo "  ✅ 已就绪（$((i*3))s）"; break; }
    [ "$i" = "30" ] && echo "  ⚠️  超时，可能还要再等几秒"
done

echo "============================================================"
echo " 浏览器打开: http://localhost:$PORT/library/"
echo " 管理员账号: admin  密码: 123456"
echo "============================================================"
xdg-open "http://localhost:$PORT/library/" 2>/dev/null || open "http://localhost:$PORT/library/" 2>/dev/null || true
