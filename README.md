## About this repo

This repo is used for hosting public releases of Obsidian, as well as our community plugins & themes directories.

Obsidian is not open source software and this repo _DOES NOT_ contain the source code of Obsidian. However, if you wish to contribute to Obsidian, you can easily do so with our extensive plugin system. A plugin guide can be found here: https://docs.obsidian.md

This repo does not accept issues, if you have questions or issues with plugins, please go to their own repo to file them. If you have questions or issues about core Obsidian itself, please post them to our community: https://obsidian.md/community

## Submit your plugin or theme

You can find a detailed explanation for submitting your [plugin here](https://docs.obsidian.md/Plugins/Releasing/Submit+your+plugin) and your [theme here](https://docs.obsidian.md/Themes/App+themes/Submit+your+theme).

## Policies

All submissions must conform with our [developer policies](https://docs.obsidian.md/Developer+policies)

### How community plugins are pulled

- Obsidian will read the list of plugins in `community-plugins.json`.
- The `name`, `author` and `description` fields are used for searching.
- When the user opens the detail page of your plugin, Obsidian will pull the `manifest.json` and `README.md` from your GitHub repo).
- The `manifest.json` in your repo will only be used to figure out the latest version. Actual files are fetched from your GitHub releases.
- If your `manifest.json` requires a version of Obsidian that's higher than the running app, your `versions.json` will be consulted to find the latest version of your plugin that is compatible.
- When the user chooses to install your plugin, Obsidian will look for your GitHub releases tagged identically to the version inside `manifest.json`.
- Obsidian will download `manifest.json`, `main.js`, and `styles.css` (if available), and store them in the proper location inside the vault.

### Announcing the First Public Release of your Plugin/Theme

- Once admitted to the plugin/theme community, you can announce the public availability of your plugin/theme:
  - [in the forums](https://forum.obsidian.md/c/share-showcase/9) as a showcase, and
  - [on the Discord Server](https://discord.gg/veuWUTm) in the channel `#updates`. (You need the `developer` role to be able to post in that channel; [you can get that role here](https://discord.com/channels/686053708261228577/702717892533157999/830492034807758859).)
- You can also announce the first working version of your plugin as a public beta before "officially" submitting it to the plugin/theme browser. That way, you can acquire some beta testers for feedback. It's recommended to use the [BRAT Plugin](https://obsidian.md/plugins?id=obsidian42-brat) to make the installation as easy as possible for interested beta testers.

## Fork 的 UOS1070 arm64 自动打包

本 fork 在 upstream 基础上增加了自动同步与自动打包：上游发布新版本后，会把官方 arm64 产物重新封装为 UOS1070 可用的 deb。

公共仓库的 fork 默认会禁用定时任务，且 60 天无活动也会自动禁用，需要手动开启一次。进入本仓库的 Actions 页面，左侧依次选中 `Sync upstream` 和 `Build UOS1070 arm64 deb`，点右上角 `...` → `Enable workflow`。开启后，`Sync upstream` 每小时 `:03` 拉取并合并上游 `master`；若 `desktop-releases.json` 有变化，会立即触发打包并发布新 release。打包脚本或 workflow 改动会自动强制重建当前版本的 release；手动 `Run workflow` 也支持 `force` 参数。

产物为 UOS1070 优化版：deb 使用 xz 压缩（避免旧版 dpkg 不支持 zstd），桌面项的 `Exec` 强制加入 `--ozone-platform=x11`，使中文输入法可正常唤醒。若已安装旧包，可执行：

```bash
sudo sed -i 's/--ozone-platform=[^ ]*//g; s|^Exec=\(/opt/Obsidian/obsidian\)|Exec=\1 --ozone-platform=x11|' /usr/share/applications/md.obsidian.Obsidian.desktop
grep '^Exec=' /usr/share/applications/md.obsidian.Obsidian.desktop
```

出现 `EMFILE: too many open files` 且 `ulimit -n` 已足够时，通常是 inotify 实例数耗尽（`fs.inotify.max_user_instances` 默认 128）。建议固化：

```bash
sudo sysctl -w fs.inotify.max_user_instances=1024
echo 'fs.inotify.max_user_instances=1024' | sudo tee -a /etc/sysctl.d/99-inotify.conf
sudo sysctl --system
```
