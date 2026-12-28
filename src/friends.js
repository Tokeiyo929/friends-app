import { error, json, notFound, readBody } from "./http.js";

export async function friends(sql, request, id) {
  if (request.method === "GET") {
    if (id === null) {
      const rows = await sql.query(`
        SELECT p.id, p.name, p.phone, p.avatar_url, p.added_at, f.resume
        FROM friends f JOIN people p ON p.id = f.id`);
      return json({ friends: rows });
    }
    const [friend] = await sql.query(`
      SELECT p.id, p.name, p.phone, p.province, p.city, p.description,
             p.avatar_url, p.notes, p.added_at, f.resume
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
  const fields = ["name", "phone", "notes"].filter((key) => typeof body[key] === "string");
  const withResume = typeof body.resume === "string";
  if (!fields.length && !withResume) return error("无可更新字段");

  // 使用同一条语句锁定好友关系并更新两张表，任何一处失败都会回滚。
  const params = [id];
  const target = withResume
    ? `UPDATE friends SET resume = $${params.push(body.resume)} WHERE id = $1 RETURNING id`
    : "SELECT id FROM friends WHERE id = $1 FOR UPDATE";
  const assignments = fields.map((key) => `${key} = $${params.push(body[key])}`);
  const query = fields.length
    ? `WITH target AS (${target})
       UPDATE people SET ${assignments.join(", ")} WHERE id IN (SELECT id FROM target) RETURNING id`
    : target;
  const rows = await sql.query(query, params);
  return rows.length ? json({ ok: true }) : notFound();
}
