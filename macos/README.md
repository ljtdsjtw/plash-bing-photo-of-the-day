# 每日壁纸 · Mac 本地版

适用于 macOS 13 或更高版本。先联网保存一张图片，以后断网也能重新打开。

## 第一次使用

1. 解压后保留 `Wallpaper.command` 和 `index.html` 在同一个文件夹。打开「终端」，输入 `cd` 和一个空格，把这个文件夹拖进窗口，按回车。
2. 运行 `/bin/zsh -f Wallpaper.command`。看到「已更新今日壁纸」后，复制终端输出中以 `/Site` 结尾的整行路径。
3. 在 Plash 菜单选择 **Local Website…**，按 ⌘⇧G，粘贴路径并打开该文件夹。选中的是更新器生成的 `Site` 文件夹。

桌面每两分钟查看一次本地文件，页面恢复显示时也会检查。第一次下载前显示渐变背景。

## 换图

下列命令都在解压后的文件夹中运行。

| 操作 | 命令 |
| --- | --- |
| 立即更新一次 | `/bin/zsh -f Wallpaper.command` |
| 开启自动更新 | `/bin/zsh -f Wallpaper.command enable` |
| 查看目录和自动更新状态 | `/bin/zsh -f Wallpaper.command status` |
| 关闭自动更新，保留图片 | `/bin/zsh -f Wallpaper.command disable` |

默认手动更新。启用自动更新时会立即尝试下载，之后由当前用户的登录任务在登录时和每 15 分钟检查一次时间。上次成功检查距今满 6 小时才联网，失败后下一次再试。更新器只向 `www.bing.com` 请求当日信息和所需的 JPEG。

## 存储位置

- 站点和最近两张不同的图片保存在 `~/Library/Application Support/io.github.ljtdsjtw.plash-bing/Site` 下。打开自动更新后，脚本和模板会复制到它的上一级目录。
- 登录任务文件为 `~/Library/LaunchAgents/io.github.ljtdsjtw.plash-bing.plist`。更换新版本时，使用新版文件夹再次运行 `enable` 即可更新脚本。
- 要完全移除，先运行 `disable`，在 Plash 中移除此网站，再删除 `~/Library/Application Support/io.github.ljtdsjtw.plash-bing` 文件夹。
