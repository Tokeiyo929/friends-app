// 接口封装 —— friends-app 后端契约
const BASE = "https://friends.tuqingyu.xyz";
const PIN_KEY = "friends_pin";

function getPin() {
  return wx.getStorageSync(PIN_KEY) || "";
}

function setPin(pin) {
  wx.setStorageSync(PIN_KEY, pin);
}

function clearPin() {
  wx.removeStorageSync(PIN_KEY);
}

function request(method, path, body) {
  return new Promise((resolve, reject) => {
    const header = { "X-Pin": getPin() };
    if (body) header["Content-Type"] = "application/json";
    wx.request({
      url: BASE + path,
      method,
      data: body,
      timeout: 20000,
      header,
      success(res) {
        if (res.statusCode === 401) {
          clearPin();
          const err = new Error("未登录");
          err.unauthorized = true;
          reject(err);
          return;
        }
        if (res.statusCode >= 200 && res.statusCode < 300) {
          resolve(res.data);
          return;
        }
        reject(new Error((res.data && res.data.error) || "请求失败：" + res.statusCode));
      },
      fail() {
        reject(new Error("网络异常，检查网络后重试"));
      },
    });
  });
}

function login(pin) {
  return new Promise((resolve, reject) => {
    wx.request({
      url: BASE + "/api/login",
      method: "POST",
      data: { pin },
      timeout: 20000,
      header: { "Content-Type": "application/json" },
      success(res) {
        if (res.statusCode === 200 && res.data && res.data.ok) resolve(res.data);
        else reject(new Error((res.data && res.data.error) || "密码错误"));
      },
      fail() {
        reject(new Error("网络异常，检查网络后重试"));
      },
    });
  });
}

function listFriends() {
  return request("GET", "/api/friends");
}

function getFriend(id) {
  return request("GET", `/api/friends/${id}`);
}

function getResume() {
  return request("GET", "/api/resume");
}

function createResume(entry) {
  return request("POST", "/api/resume", entry);
}

function updateResume(id, entry) {
  return request("PATCH", `/api/resume/${id}`, entry);
}

function deleteResume(id) {
  return request("DELETE", `/api/resume/${id}`);
}

function listPosts() {
  return request("GET", "/blog/api/posts");
}

function getPost(id) {
  return request("GET", `/blog/api/post/${id}`);
}

module.exports = {
  getPin,
  setPin,
  clearPin,
  login,
  listFriends,
  getFriend,
  getResume,
  createResume,
  updateResume,
  deleteResume,
  listPosts,
  getPost,
};
