export function json(data, status = 200) {
  return Response.json(data, { status, headers: { "Cache-Control": "no-store" } });
}

export const error = (message, status = 400) => json({ error: message }, status);
export const notFound = () => error("不存在", 404);

export async function readBody(request) {
  const value = await request.json().catch(() => null);
  return value && typeof value === "object" && !Array.isArray(value) ? value : null;
}
