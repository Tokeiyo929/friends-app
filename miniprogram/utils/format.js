// 列表/详情共用的显示逻辑（与网页版一致）
const COLORS = ["#5aac44", "#f5a623", "#4a90d9", "#e5437a", "#9b59b6", "#00b8a9", "#f0662d", "#5c7cfa"];

function displayName(c) {
  return c.remark || c.nickname || c.wechat_id || c.wxid || "(未命名)";
}

// 昵称不展示：副行只放微信号 / 手机号
function subLine(c) {
  let s = c.wechat_id || c.wxid || "";
  if (c.phone) s = (s ? s + " · " : "") + c.phone;
  return s || "";
}

function colorFor(id) {
  return COLORS[(id * 7) % COLORS.length];
}

function initialOf(c) {
  const s = displayName(c).replace(/[^\u4e00-\u9fa5a-zA-Z0-9]/g, "");
  return s.charAt(0).toUpperCase() || "#";
}

function dateText(iso) {
  if (!iso) return "";
  const d = new Date(iso);
  if (isNaN(d.getTime())) return "";
  return `${d.getFullYear()}年${d.getMonth() + 1}月${d.getDate()}日`;
}

// 履历日期（JSON Resume 风格 YYYY / YYYY-MM / YYYY-MM-DD）转中文短格式
function ymText(value) {
  const m = /^([1-2][0-9]{3})(?:-([0-1][0-9]))?/.exec(String(value || "").trim());
  if (!m) return String(value || "");
  const month = m[2] ? `${parseInt(m[2], 10)}月` : "";
  return m[1] + "年" + month;
}

// 履历时间段：end 留空 = 至今
function dateRangeText(start, end) {
  const s = ymText(start);
  if (!s) return "";
  return end ? `${s} – ${ymText(end)}` : `${s} – 至今`;
}

// 微信地区字段是英文，详情页转成中文；不显示国家（省/市都为空时才回退到国家）
const COUNTRY_ZH = {
  CN: "中国", AE: "阿联酋", AU: "澳大利亚", BE: "比利时", BW: "博茨瓦纳", NO: "挪威",
};
const PROVINCE_ZH = {
  Fujian: "福建", Guangdong: "广东", Jiangxi: "江西", Shandong: "山东", Shanghai: "上海",
  Zhejiang: "浙江", Jiangsu: "江苏", Beijing: "北京", Tianjin: "天津", Chongqing: "重庆",
  Sichuan: "四川", Hunan: "湖南", Hubei: "湖北", Henan: "河南", Anhui: "安徽", Hebei: "河北",
  Shanxi: "山西", Liaoning: "辽宁", Jilin: "吉林", Heilongjiang: "黑龙江", Shaanxi: "陕西",
  Gansu: "甘肃", Qinghai: "青海", Yunnan: "云南", Guizhou: "贵州", Guangxi: "广西",
  Hainan: "海南", Ningxia: "宁夏", Xinjiang: "新疆", Xizang: "西藏", Tibet: "西藏",
  "Inner Mongolia": "内蒙古", "Hong Kong": "香港", Macau: "澳门", Taiwan: "台湾",
  Victoria: "维多利亚", Dubai: "迪拜",
};
const CITY_ZH = {
  Fuzhou: "福州", Huizhou: "惠州", Shenzhen: "深圳", Nanchang: "南昌", Yichun: "宜春",
  Heze: "菏泽", Huangpu: "黄浦", Melbourne: "墨尔本", Xiamen: "厦门", Quanzhou: "泉州",
  Beijing: "北京", Shanghai: "上海", Guangzhou: "广州", Hangzhou: "杭州", Nanjing: "南京",
  Wuhan: "武汉", Chengdu: "成都", Chongqing: "重庆", Tianjin: "天津", Suzhou: "苏州",
  Ningbo: "宁波", Qingdao: "青岛", Jinan: "济南", Zhengzhou: "郑州", Changsha: "长沙",
  Hefei: "合肥", "Xi'an": "西安", Shenyang: "沈阳", Dalian: "大连", Harbin: "哈尔滨",
  Kunming: "昆明", Guiyang: "贵阳", Nanning: "南宁", Haikou: "海口",
};

function zh(value, map) {
  const s = String(value || "").trim();
  return (map[s] || s).trim();
}

function regionText(c) {
  if (!c) return "";
  const parts = [zh(c.province, PROVINCE_ZH), zh(c.city, CITY_ZH)].filter(Boolean);
  // 省和市同名时只显示一次（如 上海 / 上海）
  const unique = parts.filter((v, i) => parts.indexOf(v) === i);
  if (unique.length) return unique.join(" · ");
  return zh(c.country, COUNTRY_ZH);
}

module.exports = { COLORS, displayName, subLine, colorFor, initialOf, dateText, regionText, ymText, dateRangeText };
