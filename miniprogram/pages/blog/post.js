// 技术文档详情：拉 markdown，用 towxml 渲染（支持代码高亮/表格）
const api = require("../../utils/api");
const towxml = require("../../libs/towxml/index.js");

Page({
  data: {
    loading: true,
    loadErr: "",
    article: null,
  },

  onLoad(query) {
    this.id = Number(query.id);
    wx.setNavigationBarTitle({ title: "文章" });
    this.load();
  },

  load() {
    if (!this.id) {
      this.setData({ loading: false, loadErr: "缺少文章 id" });
      return;
    }
    this.setData({ loading: true, loadErr: "" });
    api
      .getPost(this.id)
      .then((res) => {
        const article = towxml(res.markdown || "", "markdown", { theme: "light" });
        this.setData({ loading: false, article });
      })
      .catch((e) => {
        if (e.unauthorized) {
          this.setData({ loading: false, loadErr: "登录已过期，请回首页重新登录" });
          return;
        }
        this.setData({ loading: false, loadErr: e.message || "加载失败" });
      });
  },

  retry() {
    this.load();
  },
});
