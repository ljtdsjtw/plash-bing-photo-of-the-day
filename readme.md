# Bing 每日壁纸

在 Plash 中将桌面设为当天的 Bing 首页图。每 6 小时检查一次，只有下一张图片加载并解码成功后才替换当前壁纸。

[下载站点文件](https://github.com/ljtdsjtw/plash-bing-photo-of-the-day/releases/download/v1.0.0/Bing-Wallpaper-Site-1.0.0.zip) · [版本与校验值](https://github.com/ljtdsjtw/plash-bing-photo-of-the-day/releases/tag/v1.0.0)

## 使用

1. 将 ZIP 解压，把包含 `index.html`、`_headers` 和 `_redirects` 的目录作为 Netlify 的站点根目录。也可以把仓库根目录设为发布目录。
2. 打开站点。在自己的域名下确认 `/api` 可以返回当天的图片信息。其他托管服务需要配置同样的代理规则，直接双击 HTML 无法访问这个接口。
3. 在 Plash 菜单中选择 “Add Website…”，粘贴部署后的站点地址。页面自行刷新，应用内无需重复设置刷新间隔。

## 断线恢复

网络请求与解码共用 20 秒超时。遇到坏图或网络中断，页面保留上一次成功显示的图片，依次等待 30 秒、2 分钟、10 分钟、30 分钟再试。恢复联网或窗口从休眠中返回时，会复查已到期的请求。首次加载前需要联网。

## 复测

用 Node.js 20 或更新版本在仓库根目录运行 `node tests/refresh.mjs`。脚本以模拟响应和时钟运行页面内的刷新逻辑，覆盖超时、坏图、重试、重复事件、过期结果和休眠恢复。本次还在浏览器中使用本地响应复核了四种窗口尺寸。发布包只含站点源码与图标。

改自 [Sindre Sorhus 的原始项目](https://github.com/sindresorhus/plash-bing-photo-of-the-day)。保留原有图标和 [MIT 许可](license)。Bing 图片由访问者加载，未随站点分发。
