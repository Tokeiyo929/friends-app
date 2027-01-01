import { error, json, notFound, readBody } from "./http.js";
import { validBirthday } from "./dates.js";

function phoneList(input) {
  if (!Array.isArray(input)) return null;
  const seen = new Set();
  const result = [];
  for (const raw of input) {
    if (typeof raw !== "string") return null;
    const phone = raw.trim();
    const digits = phone.replace(/[ ()（）-]/g, "");
    if (!/^\+?[0-9]+$/.test(digits) || seen.has(digits)) return null;
    seen.add(digits);
    result.push(phone);
  }
  return result;
}

function placeCities(config) {
  if (!config) return {};
  const map = JSON.parse(config);
  if (!map || typeof map !== "object" || Array.isArray(map)) throw new Error("组织城市配置格式错误");
  return Object.fromEntries(Object.entries(map)
    .filter(([place, city]) => place.trim() && typeof city === "string" && city.trim())
    .map(([place, city]) => [place.trim().replace(/\s+/g, " "), city.trim().replace(/市$/, "")]));
}

export async function friends(sql, request, id, cityConfig) {
  if (request.method === "GET") {
    if (id === null) {
      const rows = await sql.query(`
        SELECT p.id, p.name, p.phone, f.extra_phones, p.city, p.avatar_url, p.added_at, f.resume, f.workplace
        FROM friends f JOIN people p ON p.id = f.id`);
      return json({ friends: rows, place_cities: placeCities(cityConfig) });
    }
    const [friend] = await sql.query(`
      SELECT p.id, p.name, p.phone, f.extra_phones, f.birthday, p.city, p.description,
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
  const fields = ["name", "notes", "city"].filter(key => Object.hasOwn(body, key));
  const friendFields = ["resume", "workplace", "birthday"].filter(key => Object.hasOwn(body, key));
  if ([...fields, ...friendFields].some(key => typeof body[key] !== "string")) return error("好友字段格式错误");
  if (body.birthday?.trim() && !validBirthday(body.birthday.trim())) return error("请填写有效的生日");
  const phones = Object.hasOwn(body, "phones") ? phoneList(body.phones) : undefined;
  if (phones === null) return error("请检查电话号码格式，号码不能重复");
  if (!fields.length && !friendFields.length && !phones) return error("无可更新字段");

  // 使用同一条语句锁定好友关系并更新两张表，任何一处失败都会回滚。
  const params = [id];
  function assignment(key) {
    const optional = ["workplace", "city", "birthday"].includes(key);
    const value = optional ? body[key].trim() || null : body[key];
    return `${key} = $${params.push(value)}`;
  }
  const updates = friendFields.map(assignment);
  const assignments = fields.map(assignment);
  if (phones) {
    assignments.push("phone = $" + params.push(phones[0] ?? null));
    updates.push("extra_phones = $" + params.push(phones.slice(1)) + "::text[]");
  }
  const target = updates.length
    ? `UPDATE friends SET ${updates.join(", ")} WHERE id = $1 RETURNING id`
    : "SELECT id FROM friends WHERE id = $1 FOR UPDATE";
  const query = assignments.length
    ? `WITH target AS (${target})
       UPDATE people SET ${assignments.join(", ")} WHERE id IN (SELECT id FROM target) RETURNING id`
    : target;
  const rows = await sql.query(query, params);
  return rows.length ? json({ ok: true }) : notFound();
}
