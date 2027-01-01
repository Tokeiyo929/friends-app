// 支持 JSON Resume 的三种日期精度。结束日期按其精度包含整月或整年。
function validDate(value) {
  if (!/^[12]\d{3}(-(?:0[1-9]|1[0-2])(?:-\d{2})?)?$/.test(value)) return false;
  if (value.length !== 10) return true;
  const [year, month, day] = value.split("-").map(Number);
  return day > 0 && day <= new Date(Date.UTC(year, month, 0)).getUTCDate();
}

export function validBirthday(value) {
  // 年份未知时用闰年校验月日，不把占位年份写入数据库。
  if (value.length === 5) return validDate("2000-" + value);
  if (value.length !== 10 || !validDate(value)) return false;
  const today = new Date(Date.now() + 8 * 3600_000).toISOString().slice(0, 10);
  return value <= today;
}

export function dateError(start, end) {
  if (!validDate(start)) return "开始时间无效";
  if (end && !validDate(end)) return "结束时间无效";
  if (end && start.slice(0, end.length) > end) return "结束时间不能早于开始时间";
  return "";
}
