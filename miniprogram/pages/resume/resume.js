// 我的履历：教育经历 + 工作经历时间线，登录后可编辑（存服务端 resume 表）
// 日期遵循 JSON Resume 惯例：YYYY / YYYY-MM，结束留空 = 至今，倒序展示
const api = require("../../utils/api");
const { dateRangeText, ymText } = require("../../utils/format");

const KINDS = [
  { key: "edu", label: "教育经历" },
  { key: "work", label: "工作经历" },
];

Page({
  data: {
    loggedIn: false,
    loading: true,
    loadErr: "",
    editing: false,
    sections: [],
    total: 0,
    saving: false,
    form: null,
    formErr: "",
  },

  onLoad() {
    this.setData({ loggedIn: !!api.getPin() });
    this.load();
  },

  onPullDownRefresh() {
    this.load();
    wx.stopPullDownRefresh();
  },

  load() {
    if (!this.data.loggedIn) {
      this.setData({ loading: false, loadErr: "请先在「联系人」页输入密码登录" });
      return;
    }
    this.setData({ loading: true, loadErr: "" });
    api
      .getResume()
      .then((res) => {
        const rows = res.resume || [];
        this._rows = rows;
        this.setData({
          loading: false,
          total: rows.length,
          sections: KINDS.map((k) => ({
            key: k.key,
            label: k.label,
            entries: rows
              .filter((r) => r.kind === k.key)
              .map((r) => ({ ...r, range: dateRangeText(r.start_date, r.end_date) })),
          })),
        });
      })
      .catch((e) => {
        if (e.unauthorized) {
          this.setData({ loading: false, loggedIn: false, loadErr: "登录已过期，请回「联系人」页重新登录" });
          return;
        }
        this.setData({ loading: false, loadErr: e.message || "加载失败" });
      });
  },

  retry() {
    this.load();
  },

  toggleEdit() {
    this.setData({ editing: !this.data.editing, form: null, formErr: "" });
  },

  startAdd(e) {
    const kind = e.currentTarget.dataset.kind;
    this.setData({
      form: { id: 0, kind, start: "", end: "", title: "", subtitle: "", detail: "" },
      startText: "",
      endText: "",
      formErr: "",
    });
  },

  startEdit(e) {
    const id = Number(e.currentTarget.dataset.id);
    const row = (this._rows || []).find((r) => r.id === id);
    if (!row) return;
    this.setData({
      form: {
        id: row.id,
        kind: row.kind,
        start: row.start_date || "",
        end: row.end_date || "",
        title: row.title,
        subtitle: row.subtitle || "",
        detail: row.detail || "",
      },
      startText: ymText(row.start_date),
      endText: ymText(row.end_date),
      formErr: "",
    });
  },

  cancelForm() {
    this.setData({ form: null, formErr: "" });
  },

  noop() {},

  onField(e) {
    const field = e.currentTarget.dataset.field;
    this.setData({ ["form." + field]: e.detail.value, formErr: "" });
  },

  onStartDate(e) {
    this.setData({ "form.start": e.detail.value, startText: ymText(e.detail.value), formErr: "" });
  },

  onEndDate(e) {
    this.setData({ "form.end": e.detail.value, endText: ymText(e.detail.value), formErr: "" });
  },

  clearEnd() {
    this.setData({ "form.end": "", endText: "" });
  },

  saveForm() {
    const f = this.data.form;
    if (!f) return;
    const start = (f.start || "").trim();
    const title = (f.title || "").trim();
    if (!start || !title) {
      this.setData({ formErr: "开始时间和名称都要填" });
      return;
    }
    if (this.data.saving) return;
    this.setData({ saving: true });
    const payload = {
      kind: f.kind,
      start_date: start,
      end_date: (f.end || "").trim(),
      title,
      subtitle: (f.subtitle || "").trim(),
      detail: (f.detail || "").trim(),
    };
    const call = f.id ? api.updateResume(f.id, payload) : api.createResume(payload);
    call
      .then(() => {
        this.setData({ saving: false, form: null });
        this.load();
      })
      .catch((e) => {
        if (e.unauthorized) {
          this.setData({ saving: false, loggedIn: false, form: null, loadErr: "登录已过期，请回「联系人」页重新登录" });
          return;
        }
        this.setData({ saving: false, formErr: e.message || "保存失败" });
      });
  },

  delEntry(e) {
    const id = Number(e.currentTarget.dataset.id);
    const row = (this._rows || []).find((r) => r.id === id);
    if (!row) return;
    wx.showModal({
      title: "删除这条经历？",
      content: row.title,
      confirmText: "删除",
      confirmColor: "#ff3b30",
      success: (res) => {
        if (!res.confirm) return;
        api
          .deleteResume(id)
          .then(() => this.load())
          .catch((err) => {
            if (err.unauthorized) {
              this.setData({ loggedIn: false, loadErr: "登录已过期，请回「联系人」页重新登录" });
              return;
            }
            wx.showToast({ title: err.message || "删除失败", icon: "none" });
          });
      },
    });
  },
});
