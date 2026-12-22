const api = require("../../utils/api");
const { dateRangeText, ymText } = require("../../utils/format");
const { dateError } = require("../../utils/dates");
const { loadOnce, privateTab } = require("../../utils/load");

const KINDS = [
  { key: "edu", label: "教育经历" },
  { key: "work", label: "工作经历" },
];

Page({
  data: {
    loggedIn: false, loading: false, loadErr: "",
    editing: false, sections: [], total: 0, saving: false,
    form: null, formErr: "", startText: "", endText: "",
  },

  ...privateTab,

  clearPrivateData() {
    this._rows = [];
    this.setData({
      loggedIn: false, editing: false, saving: false, loading: false,
      sections: [], total: 0, form: null, formErr: "", loadErr: "",
      startText: "", endText: "",
    });
  },

  goLogin() {
    wx.switchTab({ url: "/pages/index/index" });
  },

  load() {
    if (!this.data.loggedIn || this.data.form || this.data.saving) return;
    return loadOnce(this, async () => {
      this.setData({ loading: true, loadErr: "" });
      try {
        const { resume } = await api.getResume();
        this.showRows(resume);
        this._lastLoad = Date.now();
      } catch (err) {
        if (!err.stale) this.setData({ loading: false, loadErr: err.message });
      }
    });
  },

  showRows(rows) {
    this._rows = rows;
    const sections = KINDS.map((kind) => ({
      ...kind,
      entries: rows.filter((r) => r.kind === kind.key)
        .map((r) => ({ ...r, range: dateRangeText(r.start_date, r.end_date) })),
    }));
    this.setData({ sections, total: rows.length, loading: false, saving: false, form: null, formErr: "" });
  },

  toggleEdit() {
    if (!this.data.saving && !this.data.form) this.setData({ editing: !this.data.editing });
  },

  openForm(e) {
    if (this.data.saving || this.data.form) return;
    const { id, kind } = e.currentTarget.dataset;
    const row = id ? this._rows.find((r) => r.id === id) : { id: 0, kind };
    if (!row) return;
    this.setData({
      form: {
        id: row.id, kind: row.kind, start: row.start_date || "", end: row.end_date || "",
        title: row.title || "", subtitle: row.subtitle || "", detail: row.detail || "",
      },
      startText: ymText(row.start_date), endText: ymText(row.end_date), formErr: "",
    });
  },

  cancelForm() {
    if (!this.data.saving) this.setData({ form: null, formErr: "" });
  },

  onField(e) {
    if (this.data.saving || !this.data.form) return;
    const { field } = e.currentTarget.dataset;
    const { value } = e.detail;
    const changes = { ["form." + field]: value, formErr: "" };
    if (field === "start" || field === "end") changes[field + "Text"] = ymText(value);
    this.setData(changes);
  },

  clearEnd() {
    if (!this.data.saving) this.setData({ "form.end": "", endText: "", formErr: "" });
  },

  async saveForm() {
    const f = this.data.form;
    if (!f || this.data.saving) return;
    const title = f.title.trim();
    if (!f.start || !title) return this.setData({ formErr: "开始时间和名称都要填" });
    const message = dateError(f.start, f.end);
    if (message) return this.setData({ formErr: message });
    this.setData({ saving: true, formErr: "" });
    const payload = {
      kind: f.kind, start_date: f.start, end_date: f.end, title,
      subtitle: f.subtitle.trim(), detail: f.detail.trim(),
    };
    try {
      const { entry } = await (f.id ? api.updateResume(f.id, payload) : api.createResume(payload));
      const rows = this._rows.filter((row) => row.id !== entry.id);
      rows.push(entry);
      rows.sort((a, b) => b.start_date.localeCompare(a.start_date) || b.id - a.id);
      this.showRows(rows);
      wx.showToast({ title: "已保存" });
    } catch (err) {
      if (!err.stale) this.setData({ saving: false, formErr: err.message });
    }
  },

  delEntry(e) {
    if (this.data.saving || this.data.form) return;
    const { id } = e.currentTarget.dataset;
    const row = this._rows.find((r) => r.id === id);
    if (!row) return;
    this.setData({ saving: true });
    wx.showModal({
      title: "删除这条经历？", content: row.title, confirmText: "删除", confirmColor: "#ff3b30",
      fail: () => this.setData({ saving: false }),
      success: async ({ confirm }) => {
        if (!this._rows.includes(row)) return;
        if (!confirm) return this.setData({ saving: false });
        try {
          await api.deleteResume(id);
          this.showRows(this._rows.filter((r) => r.id !== id));
          wx.showToast({ title: "已删除" });
        } catch (err) {
          if (err.stale) return;
          this.setData({ saving: false });
          wx.showToast({ title: err.message, icon: "none" });
        }
      },
    });
  },
});
