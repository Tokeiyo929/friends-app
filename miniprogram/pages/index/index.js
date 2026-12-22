const api = require("../../utils/api");
const { displayName, colorFor, initialOf } = require("../../utils/format");
const { loadOnce, privateTab } = require("../../utils/load");

const PAGE_SIZE = 40;

function contact(c) {
  const name = displayName(c);
  const phone = c.phone || "";
  const time = c.added_at ? Date.parse(c.added_at) : NaN;
  return {
    time: Number.isFinite(time) ? time : Infinity,
    search: (name + " " + phone).toLowerCase(),
    row: { id: c.id, name, phone, initial: initialOf(c), color: colorFor(c.id), avatar: c.avatar_url || "" },
  };
}

Page({
  data: {
    loggedIn: false, pinInput: "", loginErr: "", loggingIn: false,
    items: [], total: 0, matched: 0, keyword: "", loading: false, loadErr: "",
  },

  ...privateTab,

  clearPrivateData() {
    this._contacts = this._matches = [];
    this.setData({
      loggedIn: false, keyword: "", pinInput: "", loginErr: "",
      items: [], total: 0, matched: 0, loading: false, loadErr: "",
    });
  },

  logout() {
    api.logout();
  },

  onPinInput(e) {
    this.setData({ pinInput: e.detail.value, loginErr: "" });
  },

  async doLogin() {
    if (this.data.loggingIn) return;
    const pin = this.data.pinInput.trim();
    if (!pin) return this.setData({ loginErr: "请输入访问密码" });
    this.setData({ loggingIn: true, loginErr: "" });
    try {
      await api.login(pin);
      this.setData({ loggedIn: true, loggingIn: false, pinInput: "" });
      return this.load();
    } catch (err) {
      this.setData({ loggingIn: false, loginErr: err.message });
    }
  },

  load() {
    if (!this.data.loggedIn) return;
    return loadOnce(this, async () => {
      this.setData({ loading: true, loadErr: "" });
      try {
        const { friends } = await api.listFriends();
        this._contacts = friends.map(contact).sort((a, b) =>
          a.time - b.time || a.row.name.localeCompare(b.row.name, "zh-Hans-CN"));
        this._lastLoad = Date.now();
        this.filter(this.data.keyword, { total: friends.length, loading: false });
      } catch (err) {
        if (!err.stale) this.setData({ loading: false, loadErr: err.message });
      }
    });
  },

  filter(keyword, extra = {}) {
    const query = keyword.trim().toLowerCase();
    const contacts = this._contacts || [];
    this._matches = query ? contacts.filter((c) => c.search.includes(query)) : contacts;
    const limit = keyword === this.data.keyword ? Math.max(PAGE_SIZE, this.data.items.length) : PAGE_SIZE;
    const items = this._matches.slice(0, limit).map((c) => c.row);
    this.setData({ ...extra, keyword, items, matched: this._matches.length });
  },

  onReachBottom() {
    const offset = this.data.items.length;
    if (offset >= this.data.matched) return;
    const patch = {};
    this._matches.slice(offset, offset + PAGE_SIZE).forEach(({ row }, i) => {
      patch["items[" + (offset + i) + "]"] = row;
    });
    this.setData(patch);
  },

  onSearch(e) {
    if (e.detail.value === this.data.keyword) return;
    this.filter(e.detail.value);
  },

  clearSearch() {
    this.filter("");
  },

  openDetail(e) {
    wx.navigateTo({ url: "/pages/detail/detail?id=" + e.currentTarget.dataset.id });
  },

  onAvatarError(e) {
    const { index, id } = e.currentTarget.dataset;
    const match = this._matches && this._matches[index];
    if (!match || match.row.id !== id) return;
    match.row.avatar = "";
    this.setData({ ["items[" + index + "].avatar"]: "" });
  },
});
