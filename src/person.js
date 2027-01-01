// 两个通讯录共用的资料格式。保留仅有出生年份或月日的生日。
function validBirthday(value) {
  const today = new Date(Date.now() + 8 * 3600_000).toISOString().slice(0, 10);
  if (/^[12]\d{3}$/.test(value)) return value <= today.slice(0, 4);
  if (!/^(?:[12]\d{3}-)?\d{2}-\d{2}$/.test(value)) return false;
  const date = value.length === 5 ? "2000-" + value : value;
  const [year, month, day] = date.split("-").map(Number);
  return (value.length === 5 || date <= today) && month >= 1 && month <= 12 &&
    day > 0 && day <= new Date(Date.UTC(year, month, 0)).getUTCDate();
}

export function normalizeProfile(body) {
  if ("birthday" in body) {
    if (typeof body.birthday !== "string") return "生日格式错误";
    body.birthday = body.birthday.trim();
    if (body.birthday && !validBirthday(body.birthday)) return "请填写有效的生日";
  }
  if ("phones" in body) {
    if (!Array.isArray(body.phones)) return "电话号码应为数组";
    const seen = new Set();
    for (const [i, raw] of body.phones.entries()) {
      if (typeof raw !== "string") return "电话号码格式错误";
      const phone = raw.trim();
      const digits = phone.replace(/[ ()（）-]/g, "");
      if (!/^\+?[0-9]+$/.test(digits) || seen.has(digits)) return "请检查电话号码格式，号码不能重复";
      seen.add(digits);
      body.phones[i] = phone;
    }
  }
  return null;
}
