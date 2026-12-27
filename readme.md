# Bing 每日壁纸

在 Plash 中显示当天的 Bing 首页图。Mac 本地版保存最近两张不同的壁纸，断网重开时仍有图可用。网页版适合已有网站的用户。

[下载 Mac 本地版](https://github.com/ljtdsjtw/plash-bing-photo-of-the-day/releases/download/v1.1.0/Bing-Wallpaper-macOS-1.1.0.zip) · [下载网页版](https://github.com/ljtdsjtw/plash-bing-photo-of-the-day/releases/download/v1.1.0/Bing-Wallpaper-Site-1.1.0.zip) · [测试结果与校验值](https://github.com/ljtdsjtw/plash-bing-photo-of-the-day/releases/tag/v1.1.0)

## Mac 本地版

1. 解压后在该文件夹打开终端，联网运行 `/bin/zsh -f Wallpaper.command`。
2. 复制输出中以 `/Site` 结尾的目录。在 Plash 选择 **Local Website…**，按 ⌘⇧G，粘贴目录并打开。
3. 以后再次运行同一命令即可换图。需要自动更新时运行 `/bin/zsh -f Wallpaper.command enable`，关闭用 `/bin/zsh -f Wallpaper.command disable`。

适用于 macOS 13 或更高版本。首次下载前显示渐变背景。本地页面只读取磁盘文件，每两分钟或恢复显示时检查一次。可选的登录任务每六小时联网检查一次，失败后约十五分钟再试。[安装、自动更新及移除](macos/README.md)

更新器先核对图片地址、大小、JPEG 结束标记和系统解码结果，再切换文件。地址未变且本地文件校验通过时，复用已有图片。重新打开页面时，若当前文件缺失或无法解码，页面会尝试上一张。

## 网页版

1. 解压网页版 ZIP，将含 `index.html`、`_headers` 和 `_redirects` 的目录设为 Netlify 站点根目录。其他托管服务需配置同样的代理规则。
2. 打开自己域名下的 `/api`，确认能返回当天的图片信息。
3. 在 Plash 选择 **Add Website…**，粘贴部署后的站点地址。

网页每六小时检查一次，网络和解码共用 20 秒超时。打开着的页面在请求失败时保留当前图片，依次等待 30 秒、2 分钟、10 分钟、30 分钟再试。联网或唤醒时会复查到期的请求。新开页面需要联网。

## 实验与复测

[唤醒时的断网反馈](https://github.com/sindresorhus/Plash/issues/41)和[重新打开后保留状态的讨论](https://github.com/sindresorhus/Plash/issues/127)引出了一个问题。关闭页面再断网打开，桌面还能显示图片吗？

在 macOS 15.7.1 的独立 WebKit 视图中，给网页版提供完整 HTML 和模拟响应。联网时显示一张图，换到断网的新视图后显示零张，背景为黑色。本地版先保存测试图，再用新视图从磁盘打开。320 × 800、768 × 420、1680 × 1050 和 2560 × 1080 四种尺寸都正确显示，每种抽查九个像素。测试在页面层运行。

从源码根目录运行以下命令。

- `node tests/refresh.mjs` 需要 Node.js 20 或更新版本。覆盖网页版的超时、坏图、重试、重复事件和休眠恢复。
- `python3 -IB tests/macos_check.py` 需要 Mac、Python 3 和含 Swift 编译器的 Xcode 命令行工具。在临时目录生成色块 JPEG，用系统解码器和 WebKit 验证替换、回退、同名修复、并发写入和中断。网络和登录任务用模拟程序代替。

改自 [Sindre Sorhus 的原始项目](https://github.com/sindresorhus/plash-bing-photo-of-the-day)，保留图标和 [MIT 许可](license)。Bing 壁纸由使用者自行下载。
