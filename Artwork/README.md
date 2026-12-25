# 译镜图标

应用图标用四个青绿色切角框住白色“文”字。菜单栏采用同一轮廓，缩短“文”字的撇捺，让小尺寸下的笔画与边框保持间距。

| 应用图标 | 菜单栏的浅色与深色外观 |
| --- | --- |
| <img src="../docs/assets/lenslate.png" alt="译镜应用图标" width="128"> | ![译镜菜单栏图标](../docs/menu-template.png) |

[透明 PNG 母版](Lenslate.png) 由内置 ImageGen 生成。[应用图标打包脚本](../Tools/Icon.swift) 按母版的有效边界对齐图标，导出 16 至 1024 像素的各档资源。替换母版时请复核脚本中的尺寸和边距。

[菜单栏图标](../Sources/Brand.swift) 由 AppKit 在 20 × 20 点的画布上绘制。它使用单色模板，随系统外观着色。

## 在项目根目录重新打包

```sh
swift Tools/Icon.swift
iconutil -c icns .build/AppIcon.iconset -o Resources/AppIcon.icns
cp .build/AppIcon.iconset/icon_256x256.png docs/assets/lenslate.png
./test.sh
cp .build/menu-template.png docs/menu-template.png
```

## 应用图标生成提示词

Use case: logo-brand. Create one finished production macOS application icon for Lenslate, a precision on-screen translation utility. This is the actual isolated app icon PNG, not a presentation, not a sheet. Square composition. Transparent alpha background outside the icon.

One straight-on, perfectly square, dark midnight petrol graphite squircle tile with Apple's smooth, generous continuous corners, centered on the canvas with small equal transparent margins. Make the tile itself rich, deep and silky like dark teal anodized titanium with a subtly machined, very thin cool edge and quiet soft top-left lighting.

The whole emblem is a futuristic optical viewfinder framing one exact bold white Chinese character “文”. A single large, bright, ice white 文 with meticulously designed angular geometric strokes, like a custom heavy Chinese sans-serif logotype, perfectly formed and legible. The top short diagonal dot, broad horizontal bar, and two crossing legs must read clearly as 文. It should fill about 48% of the tile width. The glyph sits proud of the surface, very subtle white ceramic bevel and tiny close-fitting cast shadow. Keep its face clean white. Surround it with precisely four chunky L-shaped focus brackets, one at each corner of a square, each bracket identical with a crisp 45-degree cut at its outside elbow, fine bevel and clean flat terminals. All four bracket corners together occupy about 76% of the tile width. The brackets are brilliant, saturated, luminous-in-color mint turquoise machined optical glass inlays with cyan edges, subtle internal refraction and very restrained, sharp glints. Substantial strokes; legible and unforgettable even at 32 pixels. Lots of clear dark breathing room between brackets and character. No frame connecting the brackets. Strong, symmetrical silhouette. The visual feel is a beautifully engineered precision optical instrument, quiet, tactile, advanced and confident. Focus on the distinctive geometry and material contrast. Very crisp, minimal, graphic finish.

Only one glyph, exactly “文”. No other text, no A, no circles, no magnifying glass, no camera lens, no crosshair, no scanning line, no extra dashes, dots, ornament, circuitry, sparkles, glow halos, or fake HUD. No second tile or outer backdrop, no mockup, no floor, no external shadow. Full icon visible, no tilt or perspective.
