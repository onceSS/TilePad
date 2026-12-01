# TilePad

TilePad 是 macOS 的磁贴应用启动器。左侧列表支持拼音搜索和字母跳转，右侧画布支持固定应用、拖动磁贴和调整尺寸。按 ⌘, 可打开设置，调整外观、圆角和列宽。

需要 macOS 14 或更高版本。Apple Silicon 用户可[下载 TilePad](https://github.com/onceSS/TilePad/raw/refs/heads/main/dist/TilePad-macOS-arm64.zip)，解压后将 TilePad.app 放入“应用程序”。

## 从源码构建

安装 Xcode Command Line Tools，然后在项目目录运行：

```sh
swift build -c release
mkdir -p TilePad.app/Contents/{MacOS,Resources}
cp .build/release/TilePad TilePad.app/Contents/MacOS/
cp Packaging/Info.plist TilePad.app/Contents/
cp AppIcon.icns TilePad.app/Contents/Resources/
codesign --force --sign - TilePad.app
open TilePad.app
```
