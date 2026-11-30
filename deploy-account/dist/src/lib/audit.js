export async function audit(pool, e) {
    await pool.query('INSERT INTO audit_logs(user_id, actor, action, project, detail, ip) VALUES ($1,$2,$3,$4,$5,$6)', [e.userId ?? null, e.actor, e.action, e.project ?? null, JSON.stringify(e.detail ?? {}), e.ip ?? null]);
}
