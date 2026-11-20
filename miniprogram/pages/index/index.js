const api = require("../../utils/api");
const { displayName, subLine, colorFor, initialOf } = require("../../utils/format");

Page({
  data: {
    loggedIn: false,
    pinInput: "",
    loginErr: "",
    loggingIn: false,
    items: [],
    total: 0,
    keyword: "",
    loading: false,
    loadErr: "",
  },

  onLoad() {
    this.setData({ loggedIn: !!api.getPin() });
  },

  onShow() {
    if (this.data.loggedIn) this.refresh();
  },

  onPullDownRefresh() {
    this.refresh();
    wx.stopPullDownRefresh();
  },

  onPinInput(e) {
    this.setData({ pinInput: e.detail.value, loginErr: "" });
  },

  doLogin() {
    const pin = (this.data.pinInput || "").trim();
    if (!pin) {
      this.setData({ loginErr: "请输入访问密码" });
      return;
    }
    if (this.data.loggingIn) return;
    this.setData({ loggingIn: true, loginErr: "" });
    api
      .login(pin)
      .then(() => {
        api.setPin(pin);
        this.setData({ loggedIn: true, loggingIn: false, pinInput: "" });
        this.refresh();
      })
      .catch((e) => {
        this.setData({ loggingIn: false, loginErr: e.message || "密码错误" });
      });
  },

  refresh() {
    if (this._loading) return;
    this._loading = true;
    if (!this.data.items.length) this.setData({ loading: true, loadErr: "" });
    api
      .listFriends()
      .then((res) => {
        const friends = res.friends || [];
        this._items = friends.map((c) => {
          const ts = c.added_at ? new Date(c.added_at).getTime() : NaN;
          return {
            id: c.id,
            name: displayName(c),
            sub: subLine(c),
            prefix: c.prefix || "",
            initial: initialOf(c),
            color: colorFor(c.id),
            avatar: c.avatar_url || "",
            addedTs: Number.isFinite(ts) ? ts : Number.MAX_SAFE_INTEGER,
            haystack: [c.remark, c.nickname, c.wechat_id, c.wxid, c.phone]
              .filter(Boolean)
              .join(" ")
              .toLowerCase(),
          };
        });
        this.setData({ total: friends.length, loading: false, loadErr: "" });
        this.applyFilter();
      })
      .catch((e) => {
        if (e.unauthorized) {
          this.setData({ loggedIn: false, pinInput: "", items: [], total: 0 });
          return;
        }
        this.setData({ loading: false, loadErr: e.message });
      })
      .then(() => {
        this._loading = false;
      });
  },

  applyFilter() {
    const q = (this.data.keyword || "").trim().toLowerCase();
    let items = this._items || [];
    if (q) items = items.filter((it) => it.haystack.indexOf(q) >= 0);
    // 按认识时间从早到晚；没有时间的排最后，同时段按姓名
    items = items.slice().sort((a, b) => {
      const diff = a.addedTs - b.addedTs;
      if (diff) return diff;
      return a.name.localeCompare(b.name, "zh-Hans-CN");
    });
    this.setData({ items });
  },

  onSearch(e) {
    this.setData({ keyword: e.detail.value });
    this.applyFilter();
  },

  clearSearch() {
    this.setData({ keyword: "" });
    this.applyFilter();
  },

  retry() {
    this.refresh();
  },

  openBlog() {
    wx.navigateTo({ url: "/pages/blog/index" });
  },

  openResume() {
    wx.navigateTo({ url: "/pages/resume/resume" });
  },

  openDetail(e) {
    const id = e.currentTarget.dataset.id;
    wx.navigateTo({ url: "/pages/detail/detail?id=" + id });
  },

  onAvatarError(e) {
    const index = e.currentTarget.dataset.index;
    if (index === undefined) return;
    const key = "items[" + index + "].avatar";
    this.setData({ [key]: "" });
  },
});
