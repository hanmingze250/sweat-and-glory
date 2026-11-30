-- 江软新兴账号 jiangruan-account migration 001 (2026-11-30)
-- 只管人 + 付费；本库禁止出现任何健康数据字段。

CREATE TABLE IF NOT EXISTS schema_migrations (
  version int PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS projects (
  project text PRIMARY KEY,
  display_name text NOT NULL,
  status text NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS users (
  user_id uuid PRIMARY KEY,
  account_name text NOT NULL,               -- 显示原样
  account_name_lower text NOT NULL UNIQUE,  -- 大小写不敏感唯一
  password_hash text NOT NULL,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','deactivating','deactivated')),
  deactivate_at timestamptz,
  failed_count int NOT NULL DEFAULT 0,
  lock_count int NOT NULL DEFAULT 0,
  locked_until timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS user_phones (
  user_id uuid PRIMARY KEY REFERENCES users(user_id),
  phone_cipher text NOT NULL,
  phone_hash text NOT NULL UNIQUE,
  bound_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS products (
  project text NOT NULL REFERENCES projects(project),
  sku text NOT NULL,
  amount_cents int NOT NULL CHECK (amount_cents >= 0),
  list_amount_cents int,
  currency text NOT NULL DEFAULT 'CNY',
  entitlement text NOT NULL DEFAULT 'pro_lifetime',
  status text NOT NULL DEFAULT 'active',
  PRIMARY KEY (project, sku)
);

-- 订单只追加：应用账号在生产部署时收回 DELETE 权限（见 scripts/harden.sql），代码无删除路径
CREATE TABLE IF NOT EXISTS orders (
  order_no text PRIMARY KEY,
  user_id uuid REFERENCES users(user_id),
  project text NOT NULL REFERENCES projects(project),
  sku text NOT NULL,
  channel text NOT NULL,
  amount_cents int NOT NULL,
  currency text NOT NULL DEFAULT 'CNY',
  status text NOT NULL DEFAULT 'created' CHECK (status IN ('created','paid','closed','refunded')),
  pay_platform_no text,
  decoupled_at timestamptz,  -- 注销脱钩标记（订单留存、user_id 置空时打标）
  created_at timestamptz NOT NULL DEFAULT now(),
  paid_at timestamptz
);
CREATE INDEX IF NOT EXISTS idx_orders_user_project ON orders(user_id, project);
CREATE UNIQUE INDEX IF NOT EXISTS uq_orders_platform_no ON orders(pay_platform_no) WHERE pay_platform_no IS NOT NULL;

CREATE TABLE IF NOT EXISTS order_events (
  id bigserial PRIMARY KEY,
  order_no text NOT NULL REFERENCES orders(order_no),
  from_status text, to_status text NOT NULL,
  actor text NOT NULL,  -- system | payment_callback | admin:<id> | user
  reason text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS entitlements (
  user_id uuid NOT NULL REFERENCES users(user_id),
  project text NOT NULL REFERENCES projects(project),
  is_pro boolean NOT NULL DEFAULT false,
  source_order_no text REFERENCES orders(order_no),
  effective_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, project)
);

CREATE TABLE IF NOT EXISTS devices (
  user_id uuid NOT NULL REFERENCES users(user_id),
  project text NOT NULL,
  device_id text NOT NULL,
  first_seen_at timestamptz NOT NULL DEFAULT now(),
  last_seen_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, project, device_id)
);

CREATE TABLE IF NOT EXISTS refresh_tokens (
  id uuid PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES users(user_id),
  family_id uuid NOT NULL,
  token_hash text NOT NULL UNIQUE,
  project text, device_id text,
  expires_at timestamptz NOT NULL,
  revoked_at timestamptz,
  replaced_by uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_refresh_family ON refresh_tokens(family_id);
CREATE INDEX IF NOT EXISTS idx_refresh_user ON refresh_tokens(user_id);

CREATE TABLE IF NOT EXISTS captcha_challenges (
  challenge_id uuid PRIMARY KEY,
  answer_hash text NOT NULL,
  expires_at timestamptz NOT NULL,
  used_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS audit_logs (
  id bigserial PRIMARY KEY,
  user_id uuid,
  actor text NOT NULL,       -- user | admin | system
  action text NOT NULL,
  project text,
  detail jsonb NOT NULL DEFAULT '{}'::jsonb,  -- 只放脱敏字段，禁止密码/哈希/明文手机号
  ip text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_audit_user ON audit_logs(user_id, created_at);

INSERT INTO projects(project, display_name) VALUES ('damei','我的身体手帐')
  ON CONFLICT (project) DO NOTHING;
-- 大美丽 Pro：首发价 ¥28 生效，原价 ¥48（2026-11-30 用户「开工」确认计划口径）
INSERT INTO products(project, sku, amount_cents, list_amount_cents, currency, entitlement)
  VALUES ('damei','pro_lifetime', 2800, 4800, 'CNY','pro_lifetime')
  ON CONFLICT (project, sku) DO NOTHING;

INSERT INTO schema_migrations(version) VALUES (1) ON CONFLICT DO NOTHING;
