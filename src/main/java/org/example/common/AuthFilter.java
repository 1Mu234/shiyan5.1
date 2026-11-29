package org.example.common;

import org.example.model.User;
import org.example.servlet.LoginServlet;

import javax.servlet.Filter;
import javax.servlet.FilterChain;
import javax.servlet.FilterConfig;
import javax.servlet.ServletException;
import javax.servlet.ServletRequest;
import javax.servlet.ServletResponse;
import javax.servlet.annotation.WebFilter;
import javax.servlet.http.HttpServletRequest;
import javax.servlet.http.HttpServletResponse;
import javax.servlet.http.HttpSession;
import java.io.IOException;
import java.util.Arrays;
import java.util.List;

/**
 * 登录鉴权过滤器 —— Phase5 新增
 *
 * JavaEE8 / javax.servlet.Filter
 * 拦截所有请求 / ，放行：
 *   - /login (GET/POST 登录页 + 提交)
 *   - /static/* 静态资源
 *   - /index.jsp 欢迎页
 *
 * 其余路径（/book, /reader, /borrow ...）需登录，否则 302 到 /login
 * 并把原始 URL 存进 session.REDIRECT_AFTER_LOGIN，登录后自动跳回
 */
@WebFilter("/*")
public class AuthFilter implements Filter {

    /** 这些前缀放行（不需登录） */
    private static final List<String> WHITE_LIST = Arrays.asList(
            "/login",
            "/logout",
            "/static/",
            "/index.jsp",
            "/error",    // 错误页面
            "/404",
            "/health"    // 健康检查（部署验证 / 编排探活）
    );

    @Override
    public void init(FilterConfig filterConfig) throws ServletException {
        // 无初始化参数
    }

    @Override
    public void doFilter(ServletRequest request, ServletResponse response, FilterChain chain)
            throws IOException, ServletException {

        HttpServletRequest req  = (HttpServletRequest) request;
        HttpServletResponse resp = (HttpServletResponse) response;

        String uri = req.getRequestURI();
        String ctxPath = req.getContextPath();
        String path = uri.substring(ctxPath.length()); // 去掉上下文

        // ==== 白名单直接放行 ====
        if (path.isEmpty() || isWhite(path)) {
            chain.doFilter(request, response);
            return;
        }

        // ==== 检查 session ====
        HttpSession session = req.getSession(false);
        User user = session == null ? null : (User) session.getAttribute(LoginServlet.SESSION_USER_KEY);

        if (user != null) {
            // 已登录
            chain.doFilter(request, response);
        } else {
            // 未登录 → 记住来源地址 → 跳登录
            // 注意：不要把 POST 的 action 也跳回，先只处理 GET
            session = req.getSession(true);
            session.setAttribute("REDIRECT_AFTER_LOGIN", uri);
            resp.sendRedirect(ctxPath + "/login");
        }
    }

    @Override
    public void destroy() {}

    private boolean isWhite(String path) {
        for (String w : WHITE_LIST) {
            if (path.equals(w) || path.startsWith(w)) return true;
        }
        // 以 / 结尾的（比如根路径）、/WEB-INF 内部请求、/favicon.ico 等也放行
        if ("/".equals(path)) return true;
        if (path.endsWith(".css") || path.endsWith(".js") || path.endsWith(".png")
                || path.endsWith(".jpg") || path.endsWith(".gif") || path.endsWith(".svg")) {
            return true;
        }
        return false;
    }
}
