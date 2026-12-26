<div align="center">

<img src="docs/images/tilepad-icon.png" width="112" alt="TilePad 图标">

# TilePad

**用磁贴整理和启动 Mac 上的应用**

[下载 Apple Silicon 版](https://github.com/onceSS/TilePad/raw/refs/heads/main/dist/TilePad-macOS-arm64.zip) · macOS 14 或更高版本

<img src="docs/images/tilepad-macos.png" width="820" alt="TilePad 主界面（浅色主题）：左侧为应用列表与“最近添加”，右侧为可拖动的磁贴分组">

</div>

在左侧输入应用名或拼音，或点击字母跳到对应列表。把常用应用拖到右侧即可固定为磁贴，拖动可排列位置，右键可调整大小。

左侧顶部会列出最近 7 天新安装的应用（“最近添加”）；拖动左侧应用时，右侧会实时预览落点并高亮目标分组，磁贴被挤开时优先向右 / 向下让位，分组变高后下面的分组会跟着移动。磁贴也可以在分组之间拖动：拖到哪个分组，那个分组就实时为它腾位置并重排，源分组和下面的分组同步变化。右键“固定到磁贴”会直接接在目标分组最下面一行，不再留下空白。分组标题左侧的拖动手柄默认隐藏、悬停时出现（拖动可换分组/换列）；拖动磁贴或分组时，浮动的磁贴或分组会显示在左侧菜单之上。从左侧拖入应用时，光标下只跟随一个该磁贴的浮动预览（目标分组里只占位并重排）；若该应用已在磁贴中，则变为红色 🚫「已在磁贴中」的禁止提示，松手也不会重复添加。重命名磁贴时会显示该应用自己的图标。

本app用于在macOS使用类win10风格的磁贴开始界面而制作, 完全出于个人喜好

本人并不了解swift开发, 本项目完全由ai按描述完成, 如发现bug或有诉求, 请自行修改代码, 提交issue或pr

## 安装

解压下载的文件，将 `TilePad.app` 拖入“应用程序”。打开后按 `⌘ ,` 可调整外观、磁贴圆角和列宽。设置里可以用「备份」把当前设置和磁贴布局保存到指定目录，用「恢复」从备份文件还原。

<details>
<summary>从源码构建</summary>

安装 Xcode Command Line Tools，然后在项目目录运行以下命令。

```sh
sh Scripts/package.sh
open TilePad.app
```

布局算法有独立的测试脚本（不需要 Xcode）：

```sh
sh Scripts/test-layout.sh
```

</details>

## 调试

当前版本带有一组轻量日志，便于排查滚动、拖拽和布局问题：

```sh
TILEPAD_DEBUG=1 TILEPAD_LOG_FILE=/tmp/tilepad.log \
  ./TilePad.app/Contents/MacOS/TilePad     # 详细日志（滚动偏移、拖拽落点、布局提交等）
TILEPAD_DATA_DIR=/tmp/tilepad-test \
  ./TilePad.app/Contents/MacOS/TilePad     # 使用独立的数据目录（layout.json / 应用缓存），不碰真实数据
```

`TILEPAD_DEBUG` 只影响日志详细程度；不设置时只记录少量关键事件（应用扫描耗时、固定 / 拖入结果）。

## 开源协议

本项目采用 [MIT 许可证](LICENSE)。
