# 译镜图标

应用图标在蓝色渐变底上叠放两张圆角卡片。后方的卡片用白色描边，前方的白色卡片上只保留蓝色字母 A。菜单栏保留双层轮廓，在前景卡片中镂空字母 A。

| 应用图标 | 菜单栏的浅色与深色外观 |
| --- | --- |
| <img src="../docs/assets/lenslate-a.png" alt="译镜应用图标" width="128"> | ![译镜菜单栏图标](../docs/menu-template.png) |

## 应用图标

[矢量设计稿](AppIcon.svg) 的字母 A 由路径绘制，无需安装字体。[透明 PNG 母版](Lenslate.png) 由 WebKit 按原尺寸导出，包含留白和卡片阴影。[应用资源](../Resources/LenslateA.icns) 包含 16、32、128、256 和 512 点各自的普通和 Retina 版本。

更换设计时，用支持 SVG 蒙版和高斯模糊的渲染器将设计稿导出为 1024 × 1024 的透明母版，保存为 `Artwork/Lenslate.png`，再从项目根目录运行以下命令。

```sh
swift Tools/Icon.swift
iconutil -c icns .build/AppIcon.iconset -o Resources/LenslateA.icns
cp .build/AppIcon.iconset/icon_256x256.png docs/assets/lenslate-a.png
```

## 菜单栏图标

[菜单栏 SVG](../Resources/MenuBarIcon.svg) 沿用应用图标的两个圆角方框、层间留白和字母 A 的坐标，去掉底色和阴影，将 A 镂空。将原稿从 (158, 158) 起的 680 × 680 区域等比缩放到 18 × 18 点，四周各留约 1 点。[Brand.swift](../Sources/Brand.swift) 使用系统模板着色。更换 SVG 后运行测试，检查两种外观的预览。

```sh
./test.sh
cp .build/menu-template.png docs/menu-template.png
```
