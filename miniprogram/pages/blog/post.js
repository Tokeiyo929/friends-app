const api = require("../../utils/api");
const towxml = require("../../towxml/index.js");
const { loadOnce } = require("../../utils/load");

Page({
  data: { loading: true, loadErr: "", article: null },

  onLoad(query) {
    this.id = Number(query.id);
    if (query.title) {
      try {
        wx.setNavigationBarTitle({ title: decodeURIComponent(query.title) });
      } catch {
        wx.setNavigationBarTitle({ title: "文章" });
      }
    }
    return this.load();
  },

  load() {
    if (!Number.isSafeInteger(this.id) || this.id < 1) {
      return this.setData({ loading: false, loadErr: "无效的文章编号" });
    }
    return loadOnce(this, async () => {
      this.setData({ loading: true, loadErr: "" });
      try {
        const { markdown } = await api.getPost(this.id);
        const article = towxml(markdown, "markdown", {
          base: "https://tokeiyo929.github.io/blog/",
          eventData: false,
        });
        this.setData({ loading: false, article });
      } catch (err) {
        this.setData({ loading: false, loadErr: err.message });
      }
    });
  },
});
