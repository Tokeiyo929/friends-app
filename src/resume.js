import { dateError } from "./dates.js";
import { error, json, notFound, readBody } from "./http.js";

const columns = ["kind", "start_date", "end_date", "title", "subtitle", "detail"];
const projection = "id, " + columns.join(", ");

export async function resume(sql, request, id) {
  const { method } = request;
  if (method === "GET" && id === null) {
    const rows = await sql.query(`SELECT ${projection} FROM resume ORDER BY kind, start_date DESC, id DESC`);
    return json({ resume: rows });
  }
  if (method === "DELETE" && id !== null) {
    const rows = await sql.query("DELETE FROM resume WHERE id = $1 RETURNING id", [id]);
    return rows.length ? json({ ok: true }) : notFound();
  }

  const create = method === "POST" && id === null;
  if (!create && !(id !== null && method === "PUT")) return notFound();
  const body = await readBody(request);
  if (!body) return error("请求内容无效");
  const values = { kind: "edu", start_date: "", end_date: null, title: "", subtitle: "", detail: "" };
  for (const key of columns) {
    if (!(key in body)) continue;
    if (key === "end_date" && body[key] === null) values[key] = null;
    else if (typeof body[key] === "string") values[key] = body[key].trim();
    else return error("字段格式错误");
  }
  if (values.end_date === "") values.end_date = null;
  if (!["edu", "work"].includes(values.kind)) return error("经历类型错误");
  if (values.title === "" || values.start_date === "") return error("开始时间和名称必填");
  const message = dateError(values.start_date, values.end_date);
  if (message) return error(message);

  const params = columns.map(key => values[key]);
  const query = create
    ? "INSERT INTO resume (kind, start_date, end_date, title, subtitle, detail) VALUES ($1, $2, $3, $4, $5, $6)"
    : "UPDATE resume SET kind = $1, start_date = $2, end_date = $3, title = $4, subtitle = $5, detail = $6 WHERE id = $7";
  if (!create) params.push(id);
  const [entry] = await sql.query(`${query} RETURNING ${projection}`, params);
  return entry ? json({ ok: true, entry }) : notFound();
}
