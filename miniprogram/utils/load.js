const api = require("./api");
const REFRESH_MS = 60000;

// 首次加载、重试、下拉刷新共用正在进行的读取。注销时页面可直接解除旧任务。
function loadOnce(page, load) {
  if (page._pending) return page._pending;
  const task = load().finally(() => {
    if (page._pending === task) page._pending = null;
  });
  page._pending = task;
  return task;
}

async function onPullDownRefresh() {
  try {
    await this.load();
  } finally {
    wx.stopPullDownRefresh();
  }
}

// 微信 tab 切换不会重建页面。每次显示都同步会话，短时间内复用已加载的数据。
const privateTab = {
  onLoad() {
    this._unsubscribe = api.onLogout(() => this.resetSession());
  },

  resetSession() {
    this._pending = this._lastLoad = null;
    this.clearPrivateData();
  },

  onShow() {
    if (!api.getPin()) {
      if (this.data.loggedIn) this.resetSession();
      return;
    }
    if (!this.data.loggedIn) this.setData({ loggedIn: true });
    if (!this._lastLoad || Date.now() - this._lastLoad >= REFRESH_MS) return this.load();
  },

  onUnload() {
    this._unsubscribe();
  },

  onPullDownRefresh,
};

module.exports = { loadOnce, onPullDownRefresh, privateTab };
