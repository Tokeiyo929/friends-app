const api = require("../../utils/api");
const { displayName, colorFor, initialOf, dateText, regionText } = require("../../utils/format");
const { loadOnce } = require("../../utils/load");

Page({
  data: {
    c: null, name: "", initial: "", color: "", region: "", addedText: "", loading: true, error: "",
  },

  onLoad(query) {
    this.id = Number(query.id);
    if (!api.getPin()) return this.goLogin();
    this._unsubscribe = api.onLogout(() => this.goLogin());
    return this.load();
  },

  onUnload() {
    if (this._unsubscribe) this._unsubscribe();
  },

  goLogin() {
    wx.switchTab({ url: "/pages/index/index" });
  },

  load() {
    if (!Number.isSafeInteger(this.id) || this.id < 1) {
      return this.setData({ loading: false, error: "无效的好友编号" });
    }
    return loadOnce(this, async () => {
      this.setData({ loading: true, error: "" });
      try {
        const { friend: c } = await api.getFriend(this.id);
        this.setData({
          c, name: displayName(c), initial: initialOf(c), color: colorFor(c.id),
          region: regionText(c), addedText: dateText(c.added_at), loading: false,
        });
      } catch (err) {
        if (!err.stale) this.setData({ loading: false, error: err.message });
      }
    });
  },

  onAvatarError() {
    this.setData({ "c.avatar_url": "" });
  },

  copyPhone() {
    wx.setClipboardData({ data: String(this.data.c.phone) });
  },

  callPhone() {
    wx.makePhoneCall({
      phoneNumber: String(this.data.c.phone),
      fail: (err) => {
        if (!/cancel/i.test(err.errMsg)) wx.showToast({ title: "拨号失败，请复制号码", icon: "none" });
      },
    });
  },
});
