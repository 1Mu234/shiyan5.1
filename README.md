# DEPLOY —— 图书管理系统部署指南

> **读者假设**：你刚拿到这个项目目录，没有任何上下文，
> 只需要按本文档一步一步操作就能把系统跑起来。
> 本文档覆盖 Windows 和 macOS / Linux。

---

## 1. 项目是什么

- 一个**Java Web**（不是 Spring Boot 内嵌 Tomcat，是**打 WAR 包 → 部署到外部 Tomcat9**）的图书借阅管理系统。
- **技术栈**：Java 8、Servlet 4.0（JavaEE8 `javax.*`，**不是** Jakarta）、JSP、Apache DbUtils、Alibaba Druid 连接池、MySQL 8。
- **功能**：图书增删改查（书名/作者关键字搜索）、读者登记、借阅登记（事务内自动减库存+写记录）、归还登记（事务内自动加库存）、Filter + Session 登录鉴权、健康检查端点。
- **WAR 包名**：`library.war`。
- **默认访问路径**：`http://localhost:8080/library/`。
- **默认管理员**：账号 `admin`、密码 `123456`（MD5 存库）。

---

## 2. 环境前提（必须全部就绪）

| 依赖 | 最低版本 | 推荐版本 | 说明 |
|---|---|---|---|
| **JDK** | 1.8 | 8 或 11 | 不要用 JDK 17+（DbUtils + MySQL Connector 反射限制） |
| **Maven** | 3.6 | 3.8+ | 打包 WAR |
| **MySQL Server** | 8.0 | 8.0.x | utf8mb4 字符集 |
| **Apache Tomcat** | 9.0 | 9.0.x | **必须 Tomcat9**（Tomcat10+ Jakarta 不兼容 `javax.*`） |
| **Docker**（可选） | 20.10 | 24+ | 想一键拉起 MySQL + Tomcat 时才需要 |

### 2.1 快速检查

```powershell
# Windows PowerShell
java -version; mvn -v; mysql --version
```
```bash
# macOS / Linux
java -version && mvn -v && mysql --version
```

期望 `java` 显示 `1.8.x` 或 `11.x`、`mvn` 有 3.x、`mysql` 有 8.0.x。

---

## 3. 数据库初始化

### 3.1 配置文件（三层覆盖）

数据库连接参数从 `src/main/resources/db.properties` 读，但**不用改源码就能覆盖**：

| 优先级 | 方式 | 示例 |
|---|---|---|
| 1（最高） | 系统属性 | `-Ddb.properties=/etc/library/db.properties` |
| 2 | 环境变量 | `DB_PROPERTIES=/etc/library/db.properties` |
| 3（默认） | classpath | 项目内置的 `db.properties` |

加载后，**单个键**还可以用环境变量覆盖（Docker / CI 最常用）：

| 环境变量 | 对应 properties 键 | 例子 |
|---|---|---|
| `DB_DRIVER` | driverClassName | `com.mysql.cj.jdbc.Driver` |
| `DB_URL`    | url | `jdbc:mysql://mysql:3306/library?...` |
| `DB_USER`   | username | `root` |
| `DB_PASS`   | password | `root` |
| `DB_INITIAL_SIZE` | initialSize | `5` |
| `DB_MAX_ACTIVE`   | maxActive | `20` |

> 📌 **复制模板**：`cp src/main/resources/db.properties.example src/main/resources/db.properties`，然后按需改账号/密码/端口。
>
> 📌 **部署前最后确认**：`DbManager.init()` 日志里会打印"加载了哪个 properties"，注意看 Tomcat 启动日志。

### 3.2 执行初始化脚本

脚本位置：`sql/init.sql`。建库 → 建 4 张表 → 插测试数据 + 管理员。

```powershell
# Windows PowerShell
$sql = Get-Content -Raw "sql\init.sql"
& "mysql.exe" -uroot -p123456 --default-character-set=utf8mb4 -e $sql
# 没写全路径就先 where.exe mysql 找一下
```
```bash
# macOS / Linux
mysql -uroot -p123456 --default-character-set=utf8mb4 < sql/init.sql
```

### 3.3 验证

```sql
USE library;
SHOW TABLES;                      -- 4 张表
SELECT COUNT(*) FROM book;         -- 5
SELECT COUNT(*) FROM reader;       -- 4
SELECT COUNT(*) FROM borrow_record; -- 0
SELECT COUNT(*) FROM user;         -- 1
```

### 3.4 外置 db.properties（云服务器/Docker 示例）

```bash
# 云服务器：把配置放到 /opt/library/db.properties，启动时指定
java -Ddb.properties=/opt/library/db.properties -jar ...   # 不是 Spring Boot 也能这么干
# Tomcat 里要通过 JAVA_OPTS 传：
export JAVA_OPTS="-Ddb.properties=/opt/library/db.properties"
catalina.sh start
```

---

## 4. 构建

```powershell
cd <项目根目录>
mvn clean package -DskipTests
```

- `-DskipTests`：项目没写单元测试，跳过省时间。
- 成功后看到 `BUILD SUCCESS`。
- 产物：`target/library.war`。

---

## 5. 部署（三选一）

### 5.1 方式 A：本地 Tomcat（最通用）

**① 拷贝 WAR**

```powershell
# Windows
copy target\library.war %CATALINA_HOME%\webapps\
# macOS / Linux
cp target/library.war $CATALINA_HOME/webapps/
```

**② 启动 Tomcat**

```powershell
# Windows
%CATALINA_HOME%\bin\startup.bat
# macOS / Linux
$CATALINA_HOME/bin/startup.sh
```

**③ 等应用就绪**（Tomcat 解压 WAR + DbManager 初始化，约 5~15 秒）：

```bash
# 直接等健康检查变绿
while ! curl -sf http://localhost:8080/library/health; do sleep 2; done
```

### 5.2 方式 B：一键启动脚本

项目带了两个脚本，会帮你做：**打包 → 找 Tomcat → 停旧进程 → 复制 WAR → 启动 → 打开浏览器**。

```powershell
# Windows PowerShell（要求 $env:CATALINA_HOME 或 -TomcatHome 参数）
.\scripts\start_win.ps1 -TomcatHome "D:\apache-tomcat-9.0.88"
```
```bash
# macOS / Linux（要求 TOMCAT_HOME 环境变量）
./scripts/start_linux.sh
```

### 5.3 方式 C：Docker Compose（最丝滑，要求装了 Docker Desktop）

**① 打包 WAR**（Compose 会把它挂载进 Tomcat 容器）

```powershell
mvn clean package -DskipTests
```

**② 启动**

```powershell
# Windows / macOS / Linux 通用
docker compose up -d
```

**③ 看日志**

```powershell
docker compose logs -f web       # Tomcat 日志
docker compose logs -f mysql     # MySQL 日志
```

**④ 关闭**

```powershell
docker compose down              # 删容器（保留数据卷）
docker compose down -v           # 连数据卷一起删（连 MySQL 里的库也清空了）
```

**Compose 做了什么**：
- 起一个 `mysql:8.0` 容器，挂载 `sql/init.sql` 到 `/docker-entrypoint-initdb.d/`（MySQL 首次启动自动执行）
- 起一个 `tomcat:9-jdk8-temurin` 容器（**Tomcat9 + JDK8**，与项目完全兼容）
- 把 `target/library.war` 以只读方式挂载到 Tomcat 的 `webapps/library.war`
- 通过 `DB_URL` / `DB_USER` / `DB_PASS` 等环境变量注入连接参数（DbConfig 自动识别并覆盖）
- 两个服务都有 healthcheck，MySQL 健康后才启动 Tomcat，Tomcat 健康检查用的是 `/library/health`

> 🔑 **Docker 环境变量**：所有 DB 连接参数都用 `${ENV_VAR:-default}` 语法，复制 `.env.example` 为 `.env` 改值即可：
> ```
> cp .env.example .env
> docker compose up -d
> ```

---

## 6. 验证

### 6.1 最快验证（健康检查）

```bash
# 不登录也能看
curl -s http://localhost:8080/library/health
```
期望输出：
```
status=UP
db=OK
app=library-web
```
- `db=OK` 表示 **MySQL 连接正常**
- `db=fail: xxx` 表示 WAR 起来了但数据库不通（看错误消息）

### 6.2 完整验证（PowerShell 自动跑一遍）

```powershell
.\scripts\deploy-verify.ps1 -BaseUrl "http://localhost:8080/library"
```

### 6.3 浏览器手动点

| URL | 期望 |
|---|---|
| `http://localhost:8080/library/` | 欢迎页（3 个模块卡片 + 右上角 🔐 管理员登录） |
| `http://localhost:8080/library/book` | **自动 302 → `/login`**（AuthFilter 拦截）|
| `http://localhost:8080/library/login` | 登录表单 |

登录：`admin / 123456`

登录后可访问：

| 功能 | URL |
|---|---|
| 图书列表（支持书名/作者关键字） | `/book` |
| 借阅登记（选图书+读者） | `/borrow?action=borrow` |
| 借阅记录（含归还按钮） | `/borrow` |
| 退出 | `/login?action=logout` |

---

## 7. 故障分支（Troubleshooting Tree）

> 下面按"先看到什么 → 再查什么 → 修什么"的顺序排。**一条一条对着走**，不要跳步。

---

### 🔴 分支 1：Tomcat 启动秒退（黑窗口一闪而过）

**① Windows**：`cmd` 里手动跑 startup.bat，看报错。
```cmd
cd %CATALINA_HOME%\bin
startup.bat pause     :: pause 让黑窗口不会自动关
```
常见报错 + 修法：

| 报错 | 原因 | 修法 |
|---|---|---|
| `'java' is not recognized` | JAVA_HOME 没配 | 系统属性 → 环境变量 → 新建 `JAVA_HOME=D:\jdk8`（指向 JDK 根目录不是 bin），确保 `%JAVA_HOME%\bin` 在 PATH 里 |
| `java.net.BindException: Address already in use: bind :8080` | 端口冲突 | 分支 2 |
| `SEVERE: Error initializing Apache Tomcat` | Tomcat 目录损坏 | 重新解压 Tomcat9 压缩包 |

**② Linux / macOS**：
```bash
$CATALINA_HOME/bin/startup.sh
tail -n 50 $CATALINA_HOME/logs/catalina.out
```

---

### 🔴 分支 2：端口冲突（BindException）

```java
java.net.BindException: Address already in use: bind :8080
```

**① 找到哪个进程占了 8080**

```powershell
# Windows
netstat -ano | findstr :8080
# 看到最后一列是 PID → 杀
taskkill /F /PID 12345
```
```bash
# macOS / Linux
lsof -i :8080
# 看到 PID → 杀
kill -9 12345
```

**② 或者改 Tomcat 端口**

打开 `$TOMCAT_HOME/conf/server.xml`，搜 `Connector port="8080"` 改成比如 `8081`，然后访问 URL 跟着改 `http://localhost:8081/library/`。

---

### 🔴 分支 3：数据库连接失败（日志里有 SQLException）

Tomcat 启动后日志有：
```
[警告] 数据库连接池初始化失败：...Communications link failure
```

**① MySQL 是不是真的在跑**

```powershell
# Windows
net start | findstr MySQL
mysql -uroot -p -e "SELECT 1"
```
```bash
# Linux/macOS
systemctl status mysql
mysql -uroot -p -e "SELECT 1"
```

**② 账号密码 / 端口对不对**

看 `db.properties` 或环境变量 `DB_USER` / `DB_PASS` / `DB_URL`。典型坑：
- MySQL 端口不是 3306，URL 里没改；
- Docker 里 MySQL 容器名是 `mysql`，所以 URL 应该是 `jdbc:mysql://mysql:3306/library`（**不是** `localhost`！）

**③ MySQL 是不是拒绝远程连接（Docker 场景常见）**

容器里 Tomcat 用 `root` 连 MySQL，MySQL 默认 root 只允许 `localhost`。检查：
```sql
-- 在 MySQL 容器里执行
SELECT user, host FROM mysql.user;
-- 如果 root 的 host 是 'localhost' 就改：
CREATE USER IF NOT EXISTS 'root'@'%' IDENTIFIED BY 'root';
GRANT ALL ON *.* TO 'root'@'%' WITH GRANT OPTION;
FLUSH PRIVILEGES;
```
本项目 docker-compose.yml 用的是官方 MySQL 镜像，**不会有这个问题**（官方镜像默认允许 root 远程）。但如果你自己装的 MySQL 有这个问题。

**④ DbBeanHandler 类型不兼容**

错误信息是：`Cannot set createTime: incompatible types, cannot convert java.time.LocalDateTime to java.util.Date`。根因是 MySQL 8 JDBC 4.2 把 `DATETIME` 返回成 `LocalDateTime`，BeanProcessor 直接塞 Date 字段抛异常。
**修法**：确保 `target/library.war` 里有我们重写过的 `org.example.common.DbBeanHandler.class`，老项目用的是原生 DbUtils BeanProcessor，重打包即可。

---

### 🔴 分支 4：Tomcat 版本不对（404 + 一堆 javax 类找不到）

**检查方式**：
```bash
$CATALINA_HOME/bin/version.sh   # 应该输出 Tomcat 9.x.x
```

**现象**：部署后所有页面 404 + 日志里有：
```
ClassNotFoundException: org.apache.catalina.xxx.xxx
```
或者 Tomcat10 上：
```
NoClassDefFoundError: javax.servlet.http.HttpServlet
```

**修法**：
- **Tomcat 10+** → 改用 **Tomcat 9.0.x**（官方直接下 `apache-tomcat-9.0.xx-windows-x64.zip` 或用 Docker 镜像 `tomcat:9-jdk8-temurin`）。
- **Tomcat 8.x** → 升级到 9（8 不支持 Servlet 4.0）。

---

### 🔴 分支 5：WAR 包没解压（Tomcat 不生效）

**检查方式**：看 `$TOMCAT_HOME/webapps/` 目录里，有没有两个东西 —— `library.war` **和** `library/` 解压目录。

- **只有 `library.war`，没解压** → Tomcat 可能没跑，或者 `server.xml` 里 Host 的 `autoDeploy="false"` / `deployOnStartup="false"`。改 server.xml：
  ```xml
  <Host name="localhost"  appBase="webapps" unpackWARs="true" autoDeploy="true" deployOnStartup="true">
  ```
- **有 `library/`，但解压内容不全** → 手动删干净再重启：
  ```bash
  rm -rf $CATALINA_HOME/webapps/library $CATALINA_HOME/webapps/library.war
  # 重新复制 WAR
  cp target/library.war $CATALINA_HOME/webapps/
  # 重启 Tomcat
  $CATALINA_HOME/bin/shutdown.sh && $CATALINA_HOME/bin/startup.sh
  ```
- **IDEA exploded 模式** → Deployment 标签里 Application artifact 选 `war exploded`，Application context 填 `/library`（**斜杠开头，别写 library 没斜杠**）。

---

### 🔴 分支 6：上下文路径错误（404）

表现：访问 `http://localhost:8080/library/` 404，`http://localhost:8080/` 也 404。

**① 看 webapps 下到底解压成什么目录名**

```bash
ls $CATALINA_HOME/webapps/
# 期望看到 library/
```

如果看到的是 `library#1/` 或 `shiyan5/`（IDEA 部署了两次同名 artifact），改 IDEA → Deployment → Application artifact 选 **唯一** 的那个，Application context 设 `/library`。

**② Tomcat 手动指定 context**（不想改 webapps 目录名）

`$TOMCAT_HOME/conf/Catalina/localhost/library.xml`（没有就新建）：
```xml
<Context path="/library" docBase="D:\javaee实验报告\shiyan5\target\library" reloadable="true"/>
```

---

### 🔴 分支 7：登录后立刻跳回登录页（Cookie / Session 问题）

**① 浏览器 F12 → Application → Cookies → `localhost`**，看有没有 `JSESSIONID`。

- **没有** → Tomcat 的 `context.xml` 里 `<Context>` 的 `cookie-config.useHttpOnly="true"` + 浏览器隐私模式拦了。临时修：关掉浏览器隐私模式。
- **有，但每次刷新换一个** → Tomcat session 存内存，重启 Tomcat 就全丢了。正常现象。
- **换浏览器就不行** → 某些浏览器隐私模式会跨站拦截 Cookie。

**② Session cookie 路径对不对**

Tomcat 默认 path 是 `/library`，应该是对的。但如果 IDEA Deployment 里 context 设成了 `/`，Cookie path 变成 `/`，那就多刷新试试。

---

### 🔴 分支 8：登录失败（admin/123456 登不上）

**① 看 user 表是不是空的**

```sql
SELECT COUNT(*) FROM library.user;   -- 应该返回 1
SELECT username, password FROM library.user;
-- password 应该是 e10adc3949ba59abbe56e057f20f883e（123456 的 MD5）
```

**② db.properties 里 DB_URL 指向的库是不是 `library`**

`jdbc:mysql://localhost:3306/library?...` 的 `library` 那个词别漏了。

**③ 密码含特殊字符（Docker Compose .env 里）**

`.env` 里如果密码含 `#` 或空格，整个值要加引号：`DB_PASS="p@ss word"`。

---

## 8. 部署工件清单

> 下列每个文件都在**仓库里**，直接拿来用。如果有缺失，说明构建或拉仓库不完整。

| 工件 | 仓库路径 | 用途 |
|---|---|---|
| **WAR 包** | `target/library.war` | Tomcat 直接部署的产物（`mvn package` 生成） |
| **Docker Compose** | [docker-compose.yml](file:///d:/javaee实验报告/shiyan5/docker-compose.yml) | 一键起 MySQL 8 + Tomcat 9 + 挂载 WAR |
| **Docker ignore** | `.dockerignore` | 构建 Docker 上下文时排除无关文件 |
| **环境变量模板** | [.env.example](file:///d:/javaee实验报告/shiyan5/.env.example) | 复制成 `.env` 改值，Docker 自动读 |
| **数据库配置模板** | [src/main/resources/db.properties.example](file:///d:/javaee实验报告/shiyan5/src/main/resources/db.properties.example) | 外置配置文件模板（云服务器挂载用） |
| **数据库初始化脚本** | [sql/init.sql](file:///d:/javaee实验报告/shiyan5/sql/init.sql) | 建库 + 建 4 张表 + 插测试数据 |
| **一键启动脚本（Windows）** | [scripts/start_win.ps1](file:///d:/javaee实验报告/shiyan5/scripts/start_win.ps1) | PowerShell：打包 + 找 Tomcat + 部署 + 启动 + 开浏览器 |
| **一键启动脚本（Linux/macOS）** | [scripts/start_linux.sh](file:///d:/javaee实验报告/shiyan5/scripts/start_linux.sh) | bash：同上 |
| **部署验证脚本（Windows）** | [scripts/deploy-verify.ps1](file:///d:/javaee实验报告/shiyan5/scripts/deploy-verify.ps1) | PowerShell：部署后自动跑 7 项检查（健康/欢迎页/未登录拦截/登录页/完整登录流程）|
| **部署验证脚本（Linux/macOS）** | [scripts/deploy-verify.sh](file:///d:/javaee实验报告/shiyan5/scripts/deploy-verify.sh) | bash：同上 |
| **健康检查端点** | `/health` | Servlet：返回 UP/DEGRADED + DB 连通性（AuthFilter 白名单放行） |
| **主部署文档** | [DEPLOY.md](file:///d:/javaee实验报告/shiyan5/DEPLOY.md) | 本文档（含故障树、工件清单、Docker 章节） |
| **pom.xml** | [pom.xml](file:///d:/javaee实验报告/shiyan5/pom.xml) | 固定 WAR 包名 `library`、Java 8、Tomcat9 兼容依赖 |

**工件依赖链速查**：
```
源码 → (mvn package) → target/library.war
target/library.war → 丢进 Tomcat/webapps/ → 本地部署
target/library.war + docker-compose.yml + .env → Docker Compose 部署
target/library.war + start_win.ps1 (或 start_linux.sh) → 一键脚本部署
部署后 → (可选) scripts/deploy-verify.* 自动验证
```

---

## 9. 目录结构速览

```
shiyan5/
├── pom.xml                          # Maven 配置（WAR 打包、依赖版本）
├── DEPLOY.md                        # 本文档
├── docker-compose.yml               # MySQL 8 + Tomcat 9 一键启动
├── .dockerignore                    # Docker 上下文排除规则
├── .env.example                     # Docker Compose 环境变量模板
├── sql/
│   └── init.sql                     # 数据库初始化脚本（建库+建表+测试数据）
├── scripts/
│   ├── start_win.ps1                # 一键启动（Windows）
│   ├── start_linux.sh               # 一键启动（Linux/macOS）
│   ├── deploy-verify.ps1            # 部署后自动验证（Windows）
│   └── deploy-verify.sh             # 部署后自动验证（Linux/macOS）
├── src/main/java/org/example/
│   ├── common/
│   │   ├── DbManager.java           # Druid 连接池（单例）
│   │   ├── DbConfig.java            # ★ env var 覆盖 + -Ddb.properties 外置
│   │   ├── DbBeanHandler.java       # ★ 下划线→驼峰 + LocalDateTime→Date 兼容
│   │   ├── DbInitListener.java      # 应用启动时初始化连接池（@WebListener）
│   │   ├── EncodingFilter.java      # UTF-8 编码过滤器
│   │   └── AuthFilter.java          # 登录鉴权（白名单含 /health /login）
│   ├── dao/
│   ├── service/
│   │   └── BorrowService.java       # ★ 借阅/归还手动事务
│   ├── servlet/
│   │   ├── BookServlet.java         # /book
│   │   ├── ReaderServlet.java       # /reader
│   │   ├── BorrowServlet.java       # /borrow
│   │   ├── LoginServlet.java        # /login
│   │   └── HealthServlet.java        # ★ /health 健康检查端点
│   └── model/
├── src/main/resources/
│   ├── db.properties                # WAR 内置默认配置
│   └── db.properties.example        # 外置配置模板
└── src/main/webapp/
    ├── index.jsp                    # 欢迎页
    └── WEB-INF/views/
```

---

## 10. 部署决策说明（300-500 字）

### 最终方案

**JavaEE 8（Servlet 4.0 + `javax.*`）→ Maven 打 WAR → 部署独立 Tomcat 9，配合外置配置（`-Ddb.properties` / 环境变量）和 Docker Compose 一键拉起 MySQL + Tomcat。** 同一产物通过三种方式交付：直接丢 webapps、一键脚本自动部署、Compose 挂载。

### 为什么 WAR + 独立 Tomcat，不用 Spring Boot FatJar

项目起点是"Phase1 手写 Dao/Service/Servlet 全链路"的教学实验。Spring Boot 内嵌 Tomcat 会把容器生命周期、webapps 目录扫描、context path 解析这些概念完全藏起来 —— 学习者只会 `java -jar app.jar`，但不知道"容器启动 → 扫描 WAR → 解压 → 初始化 Filter/Servlet → 监听 8080"这条最底层的 Java Web 运行链路。WAR 是传统 JavaEE 交付格式，这些知识换到任何 Tomcat/Jetty/GlassFish 上都能直接复用。

### 为什么坚持 JavaEE 8 / Tomcat 9，不升级 Jakarta 10

Tomcat 10 全面切换 `jakarta.*` 命名空间。本项目从 Servlet 注解、DbUtils、Druid 连接池到 MySQL Connector 全用 `javax.*` —— 纯 Servlet 项目**没有 Spring Boot 2.7 那种自动兼容层**，迁移成本等于把所有依赖换成 jakarta 版 + 全局 `import javax.` 改 `import jakarta.` + 验证兼容性。更实际的理由是：**jakarta 生态仍在过渡期**（DbUtils 1.7 最后一版仍是 `javax`，Druid jakarta 分支活跃度远低于主分支，MySQL Connector 虽然有 jakarta 但版本号跳跃大）。硬切上去反而引入额外风险，对教学项目纯粹是复杂度成本。

### 适合 / 不适合

**适合**：单机或少量实例的中小型内部系统、教学实验、原型验证、团队无 DevOps 基础设施（只有一台云主机装 Docker）。

**不适合**：多实例水平扩展（Session 存内存未托管、无负载均衡配合）、生产级安全合规（密码 MD5、无 HTTPS、无 CSRF）、微服务拆分（单体 WAR 无注册中心/配置中心，服务边界硬编码在 Dao 层）。

---

## 附录：本次部署 AI 建议复盘

> 见本文件最旧版本末尾，已保留。
