const api = require("../../utils/api");
const { loadOnce, onPullDownRefresh } = require("../../utils/load");

Page({
  data: { loading: true, loadErr: "", posts: [] },

  onLoad() {
    return this.load();
  },

  onPullDownRefresh,

  load() {
    return loadOnce(this, async () => {
      this.setData({ loading: true, loadErr: "" });
      try {
        const { posts } = await api.listPosts();
        this.setData({ loading: false, posts });
      } catch (err) {
        this.setData({ loading: false, loadErr: err.message });
      }
    });
  },

  openPost(e) {
    const { id, title } = e.currentTarget.dataset;
    wx.navigateTo({ url: "/pages/blog/post?id=" + id + "&title=" + encodeURIComponent(title) });
  },
});
