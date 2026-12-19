# 译镜图标

[透明 PNG 母版](Lenslate.png) 由内置 image_gen 工具生成。应用使用 [macOS 图标](../Resources/AppIcon.icns)，菜单栏另用 [单色矢量标记](../Sources/Brand.swift)。在项目根目录执行以下命令可从母版重新打包。

```sh
swift Tools/Icon.swift
iconutil -c icns .build/AppIcon.iconset -o Resources/AppIcon.icns
```

## 母版生成提示词

Use case: logo-brand. Create the actual finished 1024 x 1024 macOS desktop app icon for 译镜, an elegant translation lens. A single native macOS equal-sided rounded-square tile seen straight on, centered, occupying 82 percent of a square transparent canvas with equal clear padding on all four sides. The corners have the smooth continuous curvature of a macOS squircle. Inside the tile, a beautiful luminous sea-glass gradient from jade turquoise at top left through petrol teal into midnight blue at bottom right, with a fine polished edge. A single, bold, warm porcelain white uppercase “A” in the upper left partly behind a big sculpted round optical lens taking up the center-right and lower-middle. The lens is made of translucent cyan-tinted optical glass, with a thick sparkling pale aqua polished rim and a short rounded grip running toward the lower right. Floating sharply in the lens center is one large, perfectly formed, bold white Chinese character “文”. The A and 文 are the only two glyphs, evenly balanced, clearly legible and not colliding. The lens refracts light on its lower edge, gives a subtle contact shadow, brilliant top-left softbox highlights. Refined, restrained, tactile, clean 3D industrial design with a very strong simple silhouette legible at tiny sizes. All details contained inside the tile. Absolutely front-facing, square, no perspective or tilt of the tile. No other symbols, no words, no border around the image, no extra cards, no mockup, no watermark, no outer background or scenery. Transparent alpha outside the tile.
