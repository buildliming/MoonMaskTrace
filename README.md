# MoonMaskTrace

MoonMaskTrace 是一款用纯 MoonBit 实现的二值图像矢量化工具，可将 PNG 分割掩码、透明图标和黑白线稿转换为可编辑的 SVG 路径。它按亮度或透明度提取前景，沿像素边界追踪轮廓，保留孔洞、单像素细线和独立区域。项目提供可复用的核心库和命令行工具，适用于视觉标注检查和图标编辑。测试覆盖全部 512 种 3×3 掩码，并使用独立渲染器验证导出的 SVG 在原尺寸下能逐像素还原输入掩码。

## 从 PNG 导出 SVG

安装 MoonBit 和 Node.js，在仓库根目录执行。已用 `moon 0.1.20260920` 和 Node.js 24 验证。

```sh
moon run --target js cmd/main -- examples/rings.png rings.svg
moon run --target js cmd/main -- examples/horse.png horse.svg
moon run --target js cmd/main -- icon.png icon.svg --mode alpha --threshold 128
```

默认用 `--mode luma --threshold 128` 提取深色区域。亮度是 `floor((299R + 587G + 114B) / 1000)`，像素须满足 `luma < threshold` 且 `alpha > 0`。透明图标可用 `--mode alpha`，保留 `alpha >= threshold` 的像素。阈值是 0 到 255 的整数。CLI 用 `shunge/image` 解码 PNG，用 Node.js 读写文件。参数错误返回 2，转换错误返回 1。[解码库文档](https://mooncakes.io/docs/shunge/image)

## 调用核心库

在 `moon.pkg` 中导入 `"shunge/moonmasktrace/trace" @trace`。核心库直接接收行优先排列的布尔掩码，`true` 为前景。

```moonbit
let mask : @trace.Mask = {
  width: 3,
  height: 3,
  pixels: [true, true, true, true, false, true, true, true, true],
}
let rings = @trace.trace(mask)
let svg = @trace.to_svg(mask.width, mask.height, rings)
```

前景采用四连通，背景采用八连通。只在角点相碰的前景像素各自保留轮廓，能沿对角通往图外的背景属于外部。坐标是像素边缘上的整数，原点在左上角。`Ring.points` 的末点隐式连接首点，同一直线上的中间点会合并。外环顺时针，内孔逆时针。共享角点可以在轮廓上出现多次。

SVG 用一个可编辑的复合路径和 `evenodd` 填充，轮廓在原尺寸处保持像素精确。放大时仍遵循原始像素边界，包括斜边的阶梯形状。[SVG 填充规范](https://www.w3.org/TR/SVG/painting.html#FillRuleProperty)

## 验证

```sh
moon check --target all --deny-warn
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
moon test --target wasm --deny-warn
```

核心测试穷举 512 种 3×3 掩码，逐个在像素中心采样，另测孔内岛、单像素、对角连通、贴边和非法输入。

独立 SVG 验证用 Pillow 生成输入，用 Qt SVG 重新渲染 CLI 生成的文件。它逐像素比较透明度，覆盖示例 PNG、亮度阈值、Alpha 阈值和非法输入。

```sh
python -m pip install Pillow==12.3.0 PySide6==6.9.2
python tools/verify_cli.py
```

验证输出保存在 `out/verification/`。示例素材如下。

- `horse.png` 取自 scikit-image 的黑白剪影样本，原作者为 Andreas Preuss，按 CC0 提供。[样本说明](https://scikit-image.org/docs/stable/api/skimage.data.html#skimage.data.horse) · [Openclipart 原作](https://openclipart.org/detail/158377/horse-by-marauder)
- `moonvision-input.png` 和 `moonvision-letterbox.png` 取自 MoonVision 0.2.5 的 `letterbox_7x7_True` 测试用例。示例选取变换前后掩码的类别 `2` 作为前景。[MoonVision 用例](https://github.com/buildliming/moonvision/blob/v0.2.5/verification/extended_augmentation_reference.json)
