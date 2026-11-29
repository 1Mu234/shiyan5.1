package org.example.servlet;

import org.example.common.DbManager;
import org.example.model.User;

import javax.servlet.ServletException;
import javax.servlet.annotation.WebServlet;
import javax.servlet.http.HttpServlet;
import javax.servlet.http.HttpServletRequest;
import javax.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.io.PrintWriter;
import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;

/**
 * 健康检查端点
 *   GET /health  → 纯文本/plain，返回 up / down + 数据库连通性
 *
 * 用途：
 *   1. Docker / 云服务器编排探活（例如 docker-compose healthcheck）
 *   2. 部署后快速验证（不登录也能看数据库是否 OK）
 *   3. 运维监控系统（Prometheus / 阿里云 ARMS 等）
 *
 * 注意：/health 路径要在 AuthFilter 白名单里（见 AuthFilter.isWhite）
 */
@WebServlet("/health")
public class HealthServlet extends HttpServlet {

    @Override
    protected void doGet(HttpServletRequest req, HttpServletResponse resp)
            throws ServletException, IOException {

        resp.setContentType("text/plain;charset=UTF-8");
        PrintWriter out = resp.getWriter();
        boolean dbOk = false;
        String dbInfo = "not-checked";

        try (Connection conn = DbManager.getConnection();
             Statement st = conn.createStatement();
             ResultSet rs = st.executeQuery("SELECT 1")) {
            if (rs.next()) { dbOk = true; dbInfo = "ok"; }
        } catch (SQLException e) {
            dbInfo = "fail: " + e.getMessage().replace('\n', ' ').replace('\r', ' ');
        }

        if (dbOk) {
            resp.setStatus(HttpServletResponse.SC_OK);
            out.println("status=UP");
            out.println("db=OK");
        } else {
            resp.setStatus(HttpServletResponse.SC_SERVICE_UNAVAILABLE);
            out.println("status=DEGRADED");
            out.println("db=" + dbInfo);
        }
        out.println("app=library-web");
        out.flush();
    }
}
