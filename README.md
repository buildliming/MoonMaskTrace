# MoonMaskTrace
MoonMaskTrace 是一款用纯 MoonBit 实现的二值图像矢量化工具，可将 PNG 分割掩码、透明图标和黑白线稿转换为可编辑的 SVG 路径。它按亮度或透明度提取前景，沿像素边界追踪轮廓，保留孔洞、单像素细线和独立区域。项目提供可复用的核心库和命令行工具，适用于视觉标注检查和图标编辑。测试覆盖全部 512 种 3×3 掩码，并使用独立渲染器验证导出的 SVG 在原尺寸下能逐像素还原输入掩码。

## 示例

`examples/rings.png` 包含内孔、孔内岛、单像素线和对角接触。

```sh
moon run --target js cmd/main -- examples/rings.png rings.svg
```

`examples/horse.png` 取自 scikit-image，由 Andreas Preuss 创作并按 CC0 提供。[样本说明](https://scikit-image.org/docs/stable/api/skimage.data.html#skimage.data.horse)

`examples/moonvision-input.png` 和 `examples/moonvision-letterbox.png` 是 MoonVision 0.2.5 的 `letterbox_7x7_True` 用例中，变换前后类别 `2` 的掩码。[MoonVision 用例](https://github.com/buildliming/moonvision/blob/v0.2.5/verification/extended_augmentation_reference.json)
