-- 生产硬化（部署时以 postgres 超级用户对应用库执行一次）：
-- 订单只追加第二层保证：应用账号无 DELETE 权限，状态流转只走 UPDATE + order_events 留痕。
REVOKE DELETE ON orders, order_events FROM jiangruan_account;
REVOKE TRUNCATE ON ALL TABLES IN SCHEMA public FROM jiangruan_account;
