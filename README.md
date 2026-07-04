# PackPilot — npm 启动管理器

为 monorepo 设计的 macOS 启动器:指定一个根目录,自动发现所有 `package.json`,
把散落在各包里的 scripts 聚合到一个面板,一键启动 / 停止 / 重启,并实时查看日志。

## 运行

```bash
swift run        # 或 swift build && .build/debug/PackPilot
```

需要 macOS 14+、Swift 6 工具链(Xcode 16+)。非沙盒运行,以便启动本地进程。

## 功能

- **monorepo 扫描**:添加一个根目录,递归发现所有含 scripts 的 `package.json`
  (跳过 `node_modules` / `dist` / `.git` 等),也可手动添加单个包。
- **包管理器**:按 lockfile 自动检测(npm / yarn / pnpm / bun),向上回溯到 monorepo
  根的共享 lockfile;每个包可在详情页手动覆盖,并持久化。
- **进程管理**:通过登录 shell 解析真实 PATH(兼容 nvm / Homebrew);脚本在独立进程组中
  启动,停止时 `kill(-pgid)` 连同子进程(node 等)一起结束,不留孤儿进程。
- **重启**:先终止并等待退出,再用相同参数重新拉起,日志保留。
- **实时日志**:逐行捕获 stdout/stderr,剥离 ANSI 转义,识别并高亮 URL /日志级别。全局
  控制台常驻底部,以标签页在所有项目已启动的脚本间切换,可整块选择 / ⌘A / 复制。
- **仪表盘**:总览页展示包数量 / 运行中 / monorepo 数,「Running now」快捷操作,以及根据
  使用历史(启动频次、运行时长)推荐的「Recommended」脚本,一键启动。
- **依赖更新**:在包详情页运行 `<pm> outdated`,解析 npm / pnpm / yarn 的 JSON,勾选需要
  更新的依赖并一键应用(bun 暂无稳定 JSON,给出友好提示)。
- **菜单栏 / 后台运行**:可显示菜单栏图标,从下拉菜单查看运行中脚本并快速停止 / 重启 / 打开
  链接;可隐藏 Dock 图标改为纯菜单栏应用;开启「后台运行」后关闭窗口只隐藏、App 继续运行。
- **设置**:侧边栏「Settings」中调整常用项 —— 控制台字体大小、回滚行数、默认自动滚动、
  重启时清空日志、停止后强制结束前的宽限秒数、退出时若有脚本在运行是否二次确认;显示 Dock /
  菜单栏图标、后台运行;以及外观(浅色 / 深色 / 跟随系统、背景不透明度、三层背景光晕)。

退出 App 时会强制结束所有已启动的脚本(可在设置中开启退出确认)。

## 打包

`scripts/make-app.sh` 会构建一个带图标(`AppIcon.icns`)的 `PackPilot.app`。

## 配置存储

均位于 `~/Library/Application Support/PackPilot/`(旧版 `PUI/` 目录会自动迁移):

- `config.json`:扫描根、手动包、包管理器覆盖。
- `settings.json`:常用设置。
- `run-history.json`:各脚本的启动次数与运行时长(用于仪表盘推荐)。
