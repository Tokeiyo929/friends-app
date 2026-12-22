const BASE = "https://friends.tuqingyu.xyz";
const PIN_KEY = "friends_pin";
const listeners = new Set();
let generation = 0;

function getPin() {
  return wx.getStorageSync(PIN_KEY) || "";
}

function logout() {
  wx.removeStorageSync(PIN_KEY);
  generation++;
  listeners.forEach((reset) => reset());
}

function onLogout(reset) {
  listeners.add(reset);
  return () => listeners.delete(reset);
}

function request(method, path, data) {
  const privateRoute = path.startsWith("/api/") && path !== "/api/login";
  const session = generation;
  const header = data ? { "Content-Type": "application/json" } : {};
  if (privateRoute) header["X-Pin"] = getPin();
  return new Promise((resolve, reject) => {
    function stale() {
      if (!privateRoute || session === generation) return false;
      reject(Object.assign(new Error("会话已变更"), { stale: true }));
      return true;
    }
    wx.request({
      url: BASE + path, method, data, header, timeout: 20000,
      success(res) {
        if (stale()) return;
        if (res.statusCode === 401 && privateRoute) {
          logout();
          reject(Object.assign(new Error("请重新登录"), { stale: true }));
        } else if (res.statusCode >= 200 && res.statusCode < 300 && res.data && typeof res.data === "object") {
          resolve(res.data);
        } else {
          reject(new Error((res.data && res.data.error) || "请求失败，请稍后重试"));
        }
      },
      fail() {
        if (!stale()) reject(new Error("网络异常，检查网络后重试"));
      },
    });
  });
}

async function login(pin) {
  const result = await request("POST", "/api/login", { pin });
  if (!result.ok) throw new Error("登录失败");
  wx.setStorageSync(PIN_KEY, pin);
  generation++;
}

module.exports = {
  getPin, login, logout, onLogout,
  listFriends: () => request("GET", "/api/friends"),
  getFriend: (id) => request("GET", "/api/friends/" + id),
  getResume: () => request("GET", "/api/resume"),
  createResume: (entry) => request("POST", "/api/resume", entry),
  updateResume: (id, entry) => request("PUT", "/api/resume/" + id, entry),
  deleteResume: (id) => request("DELETE", "/api/resume/" + id),
  listPosts: () => request("GET", "/blog/api/posts"),
  getPost: (id) => request("GET", "/blog/api/post/" + id),
};
