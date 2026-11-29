package org.example.common;

import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.Properties;

/**
 * 数据库配置加载器
 *
 * 查找优先级（后者覆盖前者）：
 *   1. 系统属性 -Ddb.properties=/absolute/path/db.properties  （云服务器/Docker 挂载外置）
 *   2. 环境变量  DB_PROPERTIES=/absolute/path/db.properties   （同 1，不同写法）
 *   3. classpath 下的 db.properties                           （WAR 包内置默认值）
 *
 * 加载后，**单个键** 还可以被环境变量覆盖（部署时改密码/端口不用改文件）：
 *   DB_DRIVER → driverClassName
 *   DB_URL    → url
 *   DB_USER   → username
 *   DB_PASS   → password
 *   DB_INITIAL_SIZE → initialSize
 *   DB_MAX_ACTIVE   → maxActive
 *   DB_MIN_IDLE     → minIdle
 *   DB_MAX_WAIT     → maxWait
 *
 * 用途：让云服务器、Docker Compose、本地三种部署场景都不用改源码/重打包。
 */
public class DbConfig {

    private static final Properties PROPS = new Properties();

    static {
        load();
    }

    private static void load() {
        // Step 1: 定位 properties 文件
        Path external = resolveExternalPath();
        try {
            if (external != null && Files.exists(external)) {
                try (InputStream in = Files.newInputStream(external)) {
                    PROPS.load(in);
                    System.out.println("[DbConfig] ✅ 加载外置 db.properties：" + external.toAbsolutePath());
                }
            } else {
                // 回退：classpath 内置
                try (InputStream in = DbConfig.class.getClassLoader().getResourceAsStream("db.properties")) {
                    if (in == null) {
                        throw new RuntimeException("找不到 db.properties —— "
                                + "既没有外置文件，也不在 classpath 里。"
                                + "请通过 -Ddb.properties=... 或 DB_PROPERTIES 指定");
                    }
                    PROPS.load(in);
                    System.out.println("[DbConfig] ✅ 加载 classpath 内置 db.properties");
                }
            }
        } catch (IOException e) {
            throw new RuntimeException("[DbConfig] 加载 db.properties 失败：" + e.getMessage(), e);
        }

        // Step 2: 用环境变量覆盖单键（部署时最常用）
        String ov;
        if ((ov = env("DB_DRIVER"))     != null) PROPS.setProperty("driverClassName", ov);
        if ((ov = env("DB_URL"))        != null) PROPS.setProperty("url", ov);
        if ((ov = env("DB_USER"))       != null) PROPS.setProperty("username", ov);
        if ((ov = env("DB_PASS"))       != null) PROPS.setProperty("password", ov);
        if ((ov = env("DB_INITIAL_SIZE")) != null) PROPS.setProperty("initialSize", ov);
        if ((ov = env("DB_MAX_ACTIVE"))   != null) PROPS.setProperty("maxActive", ov);
        if ((ov = env("DB_MIN_IDLE"))     != null) PROPS.setProperty("minIdle", ov);
        if ((ov = env("DB_MAX_WAIT"))     != null) PROPS.setProperty("maxWait", ov);
    }

    private static Path resolveExternalPath() {
        // 系统属性优先级高于环境变量
        String p = System.getProperty("db.properties");
        if (p != null && !p.trim().isEmpty()) return Paths.get(p.trim());
        p = System.getenv("DB_PROPERTIES");
        if (p != null && !p.trim().isEmpty()) return Paths.get(p.trim());
        return null;
    }

    /** 环境变量读取（null 安全） */
    private static String env(String key) {
        String v = System.getenv(key);
        return (v == null || v.isEmpty()) ? null : v;
    }

    public static String get(String key) {
        return PROPS.getProperty(key);
    }

    // ===== 便捷 getter =====
    public static String getDriver()      { return get("driverClassName"); }
    public static String getUrl()         { return get("url"); }
    public static String getUsername()    { return get("username"); }
    public static String getPassword()    { return get("password"); }
    public static String getInitialSize() { return get("initialSize"); }
    public static String getMaxActive()   { return get("maxActive"); }
    public static String getMinIdle()     { return get("minIdle"); }
    public static String getMaxWait()     { return get("maxWait"); }
}
