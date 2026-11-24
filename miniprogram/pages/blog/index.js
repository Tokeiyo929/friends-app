// 技术文档列表：数据来自 friends Worker 的公开博客接口（中转 GitHub Pages 静态博客）
const api = require("../../utils/api");

Page({
  data: {
    loading: true,
    loadErr: "",
    posts: [],
  },

  onLoad() {
    this.load();
  },

  onPullDownRefresh() {
    this.load();
    wx.stopPullDownRefresh();
  },

  load() {
    this.setData({ loading: true, loadErr: "" });
    api
      .listPosts()
      .then((res) => {
        this.setData({ loading: false, posts: res.posts || [] });
      })
      .catch((e) => {
        if (e.unauthorized) {
          this.setData({ loading: false, loadErr: "登录已过期，请回「联系人」页重新登录" });
          return;
        }
        this.setData({ loading: false, loadErr: e.message || "加载失败" });
      });
  },

  retry() {
    this.load();
  },

  openPost(e) {
    const id = e.currentTarget.dataset.id;
    wx.navigateTo({ url: "/pages/blog/post?id=" + id });
  },
});
