import { error, json, notFound, readBody } from "./http.js";

export async function friends(sql, request, id) {
  if (request.method === "GET") {
    if (id === null) {
      const rows = await sql.query(`
        SELECT p.id, p.name, p.phone, p.province, p.city, p.avatar_url, p.added_at, f.resume, f.workplace
        FROM friends f JOIN people p ON p.id = f.id`);
      return json({ friends: rows });
    }
    const [friend] = await sql.query(`
      SELECT p.id, p.name, p.phone, p.province, p.city, p.description,
             p.avatar_url, p.notes, p.added_at, f.resume, f.workplace
      FROM friends f JOIN people p ON p.id = f.id WHERE f.id = $1`, [id]);
    return friend ? json({ friend }) : notFound();
  }

  if (id === null) return notFound();
  if (request.method === "DELETE") {
    // people 由多个应用共享，本接口只解除好友关系。
    const rows = await sql.query("DELETE FROM friends WHERE id = $1 RETURNING id", [id]);
    return rows.length ? json({ ok: true }) : notFound();
  }
  if (request.method !== "PATCH") return notFound();
  const body = await readBody(request);
  if (!body) return error("请求内容无效");
  const fields = ["name", "phone", "notes", "province", "city"].filter(key => Object.hasOwn(body, key));
  const friendFields = ["resume", "workplace"].filter(key => Object.hasOwn(body, key));
  if ([...fields, ...friendFields].some(key => typeof body[key] !== "string")) return error("好友字段格式错误");
  if (!fields.length && !friendFields.length) return error("无可更新字段");

  // 使用同一条语句锁定好友关系并更新两张表，任何一处失败都会回滚。
  const params = [id];
  function assignment(key) {
    const optional = ["workplace", "province", "city"].includes(key);
    const value = optional ? body[key].trim() || null : body[key];
    return `${key} = $${params.push(value)}`;
  }
  const updates = friendFields.map(assignment);
  const target = updates.length
    ? `UPDATE friends SET ${updates.join(", ")} WHERE id = $1 RETURNING id`
    : "SELECT id FROM friends WHERE id = $1 FOR UPDATE";
  const assignments = fields.map(assignment);
  const query = fields.length
    ? `WITH target AS (${target})
       UPDATE people SET ${assignments.join(", ")} WHERE id IN (SELECT id FROM target) RETURNING id`
    : target;
  const rows = await sql.query(query, params);
  return rows.length ? json({ ok: true }) : notFound();
}
