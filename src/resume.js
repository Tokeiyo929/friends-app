import dates from "../miniprogram/utils/dates.js";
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
  const partial = method === "PATCH";
  if (!create && !(id !== null && (partial || method === "PUT"))) return notFound();
  const body = await readBody(request);
  if (!body) return error("请求内容无效");
  const values = partial ? {} : { kind: "edu", start_date: "", end_date: null, title: "", subtitle: "", detail: "" };
  for (const key of columns) {
    if (!(key in body)) continue;
    if (key === "end_date" && body[key] === null) values[key] = null;
    else if (typeof body[key] === "string") values[key] = body[key].trim();
    else return error("字段格式错误");
  }
  if (values.end_date === "") values.end_date = null;
  if ("kind" in values && !["edu", "work"].includes(values.kind)) return error("经历类型错误");
  if (values.title === "" || values.start_date === "") return error("开始时间和名称必填");
  const fields = Object.keys(values);
  if (!fields.length) return error("无可更新字段");
  const params = Object.values(values);
  const placeholders = fields.map((_, index) => "$" + (index + 1));

  // 兼容只改一端日期的 PATCH。校验时读取另一端，更新时避免覆盖并发修改。
  let condition = "";
  if ("start_date" in values || "end_date" in values) {
    let { start_date: start, end_date: end } = values;
    if (start === undefined || end === undefined) {
      const [current] = await sql.query("SELECT start_date, end_date FROM resume WHERE id = $1", [id]);
      if (!current) return notFound();
      const missing = start === undefined ? "start_date" : "end_date";
      condition = ` AND ${missing} IS NOT DISTINCT FROM $${params.push(current[missing])}`;
      if (start === undefined) start = current.start_date;
      else end = current.end_date;
    }
    const message = dates.dateError(start, end);
    if (message) return error(message);
  }

  const assignments = fields.map((field, i) => field + " = " + placeholders[i]);
  const query = create
    ? `INSERT INTO resume (${fields.join(", ")}) VALUES (${placeholders.join(", ")})`
    : `UPDATE resume SET ${assignments.join(", ")} WHERE id = $${params.push(id)}${condition}`;
  const [entry] = await sql.query(`${query} RETURNING ${projection}`, params);
  if (entry) return json({ ok: true, entry });
  return condition ? error("经历已变更，请刷新后再试", 409) : notFound();
}
