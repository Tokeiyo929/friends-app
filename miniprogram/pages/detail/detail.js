const api = require("../../utils/api");
const { displayName, colorFor, initialOf, dateText, regionText } = require("../../utils/format");

Page({
  data: {
    c: null,
    name: "",
    initial: "",
    color: "#4a90d9",
    region: "",
    addedText: "",
    prefix: "",
    loading: true,
    error: "",
  },

  onLoad(query) {
    this.id = Number(query.id);
    this.load();
  },

  load() {
    this.setData({ loading: true, error: "" });
    api
      .getFriend(this.id)
      .then((res) => this.apply(res.friend))
      .catch((e) => {
        if (e.unauthorized) {
          wx.navigateBack();
          return;
        }
        this.setData({ loading: false, error: e.message });
      });
  },

  apply(c) {
    this.setData({
      c,
      name: displayName(c),
      initial: initialOf(c),
      color: colorFor(c.id),
      region: regionText(c),
      addedText: dateText(c.added_at),
      prefix: c.prefix || "",
      loading: false,
      error: "",
    });
  },

  /* ---------- 详情字段 ---------- */
  onAvatarError() {
    this.setData({ "c.avatar_url": "" });
  },

  copyField(e) {
    const field = e.currentTarget.dataset.field;
    let value = this.data.c ? this.data.c[field] : "";
    if (value == null) value = "";
    wx.setClipboardData({ data: String(value) });
  },

  callPhone() {
    const phone = this.data.c && this.data.c.phone;
    if (!phone) return;
    wx.makePhoneCall({ phoneNumber: phone, fail: () => {} });
  },
});
