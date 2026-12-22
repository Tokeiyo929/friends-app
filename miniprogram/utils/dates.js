// 支持 JSON Resume 的三种日期精度。结束日期按其精度包含整月或整年。
function validDate(value) {
  if (!/^[12]\d{3}(-(?:0[1-9]|1[0-2])(?:-\d{2})?)?$/.test(value)) return false;
  if (value.length !== 10) return true;
  const [year, month, day] = value.split("-").map(Number);
  return day > 0 && day <= new Date(Date.UTC(year, month, 0)).getUTCDate();
}

function dateError(start, end) {
  if (!validDate(start)) return "开始时间无效";
  if (end && !validDate(end)) return "结束时间无效";
  if (end && start.slice(0, end.length) > end) return "结束时间不能早于开始时间";
  return "";
}

module.exports = { dateError };
