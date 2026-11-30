# MoonMaskTrace

[![CI](https://github.com/buildliming/MoonMaskTrace/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/buildliming/MoonMaskTrace/actions/workflows/ci.yml)

MoonMaskTrace 是一款用纯 MoonBit 实现的二值图像矢量化工具，可将 PNG 分割掩码、透明图标和黑白线稿转换为可编辑的 SVG 路径。它按亮度或透明度提取前景，沿像素边界追踪轮廓，保留孔洞、单像素细线和独立区域。项目提供可复用的核心库和命令行工具，适用于视觉标注检查和图标编辑。测试覆盖全部 512 种 3×3 掩码，并使用独立渲染器验证导出的 SVG 在原尺寸下能逐像素还原输入掩码。

## 从 PNG 导出 SVG

安装 MoonBit 和 Node.js，在仓库根目录执行。此版本使用 MoonBit 1.0 RC（`moonc 1.0.0-rc1+3c0520448`）和 Node.js 24 验证。

```sh
moon run --target js cmd/main -- examples/rings.png rings.svg
moon run --target js cmd/main -- examples/horse.png horse.svg
moon run --target js cmd/main -- icon.png icon.svg --mode alpha --threshold 128
```

默认用 `--mode luma --threshold 128` 提取深色区域。亮度是 `floor((299R + 587G + 114B) / 1000)`，像素须满足 `luma < threshold` 且 `alpha > 0`。透明图标可用 `--mode alpha`，保留 `alpha >= threshold` 的像素。阈值是 0 到 255 的整数。CLI 用 `shunge/image` 解码 PNG，用 Node.js 读写文件。参数错误返回 2，转换错误返回 1。[解码库文档](https://mooncakes.io/docs/shunge/image)

## 真实照片示例

用阿波罗 17 号拍摄的地球照片提取地球外轮廓。反转亮度阈值保留明亮的地球，连通区域清理去除暗背景中的噪点并填补边缘内的小孔。右图把提取出的轮廓叠加回照片。

| 实拍照片 | 提取的轮廓 |
| --- | --- |
| ![阿波罗 17 号实拍地球](examples/blue-marble.png) | ![地球照片上的青色轮廓](examples/blue-marble-overlay.png) |

```sh
moon run --target js cmd/main -- trace examples/blue-marble.png blue-marble.svg --threshold 10 --invert --min-component-area 64 --max-hole-area 64 --verify
moon run --target js cmd/main -- svg-import blue-marble.svg blue-marble-mask.png
```

[SVG 路径](examples/blue-marble.svg) · [二值掩码](examples/blue-marble-mask.png)

原始照片编号 `AS17-148-22727`，缩放为 360 × 360 后转存为 PNG。Image courtesy of the Earth Science and Remote Sensing Unit, NASA Johnson Space Center. [NASA 原始照片](https://eol.jsc.nasa.gov/SearchPhotos/photo.pl?mission=AS17&roll=148&frame=22727) · [使用说明](https://eol.jsc.nasa.gov/FAQ/)

## 提取、清理和检查掩码

```sh
moon run --target js cmd/main -- trace examples/horse.png horse.svg --mode otsu --min-component-area 4 --max-hole-area 2 --verify
moon run --target js cmd/main -- inspect examples/rings.png --components
```

- `--mode otsu` 从非透明像素的全局亮度直方图选择阈值。均匀图像回退到亮度阈值 128。
- `--mode adaptive --radius 15 --bias 8` 用局部均值减偏差作为阈值，适合光照不均的线稿。窗口在边界裁剪，透明像素不计入均值。该模式支持最多 1,200 万像素。
- 清理依次执行 `--invert`、删除小于 `--min-component-area` 的前景连通区域、填充不大于 `--max-hole-area` 的封闭背景区域。与图像边缘连通的背景保持开放。
- `--verify` 在写入前回栅生成的轮廓并核对像素。统计报告含尺寸、前景像素数、区域数和孔洞数。`inspect --components` 还输出每个区域的面积、半开边界框 `[left, top, right, bottom]` 和像素边周长。

## PNG 与轮廓 JSON 往返

```sh
moon run --target js cmd/main -- export examples/rings.png rings.json --verify
moon run --target js cmd/main -- rasterize rings.json restored.png
moon run --target js cmd/main -- compare examples/rings.png restored.png
```

`export` 保存画布尺寸和整数轮廓，`rasterize` 用 `evenodd` 规则在像素中心采样，二值输出为前景黑、背景白的 1 位 PNG。`compare` 输出两张同尺寸掩码的正负分类计数、差异像素数、IoU 和 Dice。两张掩码的前景均为空时，IoU 和 Dice 均为 1。CLI 的轮廓 JSON 工作流支持最多 16,777,216 像素。

## 多类别标注

```sh
moon run --target js cmd/main -- labels examples/labels.png classes.svg --background 17 --verify
moon run --target js cmd/main -- labels examples/labels.png classes.json --format json --background 17 --verify
moon run --target js cmd/main -- rasterize classes.json restored-classes.png
moon run --target js cmd/main -- compare-labels examples/labels.png restored-classes.png
```

输入为不透明灰度 PNG，解码后的灰度 `0..255` 就是类别编号。低于 8 位的灰度样本会扩展到 `0..255`，灰度调色板图片按调色板的灰度值读取。`labels` 和 `compare-labels` 拒绝 16 位 PNG，以免丢弃样本低字节后合并不同类别。`--background` 默认取 0。SVG 按类别分别生成带 `data-label` 的独立路径，JSON 往返保留实际类别编号。多类回栅只扫描每层的轮廓事件和实际填充跨度，重叠时报告类别和坐标。`compare-labels` 对比两张同尺寸标签图并输出总体匹配数、差异数和逐类 IoU、Dice，包含两张图出现过的全部标签。

轮廓 JSON v1 包含 `version`、`kind`、`width`、`height`、`background` 和 `layers`。`kind` 为 `binary` 或 `labels`，每层包含 `label` 与 `rings`。每个环包含 `hole` 和整数 `points`，序列末点隐式连接首点。回栅检查边界、轴对齐和类别重叠，填充结果由环的奇偶覆盖决定。

## 翻转与旋转轮廓

```sh
moon run --target js cmd/main -- labels examples/labels.png classes.json --format json --background 17
moon run --target js cmd/main -- transform classes.json rotated.json rotate90
moon run --target js cmd/main -- rasterize rotated.json rotated.png
```

`flip-x` 左右翻转，`flip-y` 上下翻转。`rotate90`、`rotate180`、`rotate270` 均顺时针。变换直接计算像素边缘的整数坐标，保留类别、孔洞标志和环绕方向。90° 和 270° 会交换画布宽高。

## COCO 二值掩码交换

```sh
moon run --target js cmd/main -- coco-export examples/rings.png mask.json --compressed --verify
moon run --target js cmd/main -- coco-import mask.json restored.png
```

命令读写单个 COCO RLE 掩码对象。`size` 按 `[height, width]` 排列，`counts` 使用列主序并从背景段开始。导出默认生成行程数组，`--compressed` 生成 pycocotools 兼容的压缩字符串，导入接受两种表示。`coco-export` 可使用同样的阈值与清理选项。导入与导出支持最多 16,777,216 像素。[COCO Mask API](https://github.com/cocodataset/cocoapi/blob/master/PythonAPI/pycocotools/mask.py) · [参考编码实现](https://github.com/cocodataset/cocoapi/blob/master/common/maskApi.c)

## SVG 回读与局部回栅

```sh
moon run --target js cmd/main -- labels examples/labels.png classes.svg --background 17
moon run --target js cmd/main -- svg-import classes.svg restored.png
moon run --target js cmd/main -- export examples/rings.png rings.json
moon run --target js cmd/main -- crop rings.json window.png 8 8 23 23
```

`svg-import` 支持项目导出的 SVG 和相同结构的手工编辑文件。接受整数画布、匹配的零原点 `viewBox` 和闭合的正交路径。路径使用 `M/L/H/V/Z` 或相应小写相对指令，按 `evenodd` 填充。多类别 SVG 用 `data-label` 保存类别，用 `data-background` 保存背景。旧版 SVG 可通过 `--background` 明确背景编号。曲线、变换和外部资源会被明确拒绝。[SVG 路径指令](https://www.w3.org/TR/SVG/paths.html#PathData)

`crop` 的参数依次为零起点的 `X Y WIDTH HEIGHT`。它读取轮廓 JSON，并只为所选窗口分配像素。窗口左侧的轮廓仍参与奇偶填充，孔洞和类别编号与整图回栅后裁剪一致。窗口须完全位于画布内且不超过 16,777,216 像素。窗口回栅可读取超出整图 PNG 限额的画布，类别重叠检查覆盖窗口内像素。

## 调用核心库

```sh
moon add shunge/moonmasktrace@0.4.1
```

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

| 包 | 用途 |
| --- | --- |
| `trace` | 二值和多类别轮廓提取、SVG 导出 |
| `mask` | 阈值提取、连通区域清理和统计 |
| `geometry` | 版本化轮廓 JSON 编解码、整数翻转和旋转 |
| `raster` | 精确回栅、二值与多类别掩码对比 |
| `maskpng` | 二值和类别 PNG 写入、灰度标签读取 |
| `coco` | COCO 二值掩码行程编解码 |
| `svgmask` | 像素网格 SVG 路径与画布回读 |

## 第三轮性能对照

PNG 写入直接把扫描行送入 IDAT，同时计算校验值。轮廓 JSON 直接写文本，省去每个点和环的中间 JSON 树。两组对照均使用 Node.js 24.15 和 release JS 构建，优化前后输出的 SHA-256 一致。

| 本机用例 | 耗时中位数 | 进程峰值 RSS |
| --- | ---: | ---: |
| 3072×3072 单类别图回栅并写 PNG，新进程重复 3 次 | 277.2 → 159.0 ms | 168.4 → 132.7 MiB |
| 512×512 棋盘格的 131,072 个环，仅编码 JSON，热身后重复 7 次 | 331.7 → 84.4 ms | 671.5 → 315.5 MiB |

第四轮按 PNG 解码后的通道布局读取标签，灰度输入直接使用灰度样本。同一张 3072×3072 的 8 位灰度标签图作为 `compare-labels` 的两个输入，用 Node.js 24.15 release JS 交错运行两版各 5 次。与 0.3.0 相比，0.4.0 的耗时中位数从 4,520.0 ms 降到 798.9 ms，进程峰值 RSS 中位数从 825.0 MiB 降到 254.2 MiB，两版的比较报告一致。

## 验证

```sh
moon check --target all --deny-warn
moon test --target js --deny-warn
moon test --target wasm-gc --deny-warn
moon test --target wasm --deny-warn
moon test --target native --deny-warn
```

核心测试穷举 512 种 3×3 二值掩码和 729 种 3×2 三值掩码，覆盖孔内岛、单像素、对角连通、贴边和非法输入。

端到端脚本用 Pillow 独立解码生成的 PNG，用 Qt SVG 重新渲染 CLI 输出。验证覆盖二值和多类往返、清理、自适应阈值、轮廓变换、COCO 交换、SVG 回读、裁剪和错误退出。

```sh
python -m pip install Pillow==12.3.0 PySide6==6.9.2
python tools/verify_cli.py
```

COCO 格式可另用官方库对拍。脚本对 45 张固定和随机掩码核对压缩字节、非压缩行程和双向像素。

```sh
python -m pip install pycocotools==2.0.11
python tools/verify_coco_reference.py
```

用 `python tools/count_code_lines.py` 分别统计核心库、CLI 和 MoonBit 测试。统计跳过空行、整行注释、配置文件和生成产物。

验证输出保存在 `out/verification/`。示例素材如下。

- `horse.png` 取自 scikit-image 的黑白剪影样本，原作者为 Andreas Preuss，按 CC0 提供。[样本说明](https://scikit-image.org/docs/stable/api/skimage.data.html#skimage.data.horse) · [Openclipart 原作](https://openclipart.org/detail/158377/horse-by-marauder)
- `rings.png` 和 `labels.png` 是本项目构造的二值掩码和灰度标签图，用于验证孔洞、细线和类别编号的往返。
- `moonvision-input.png` 和 `moonvision-letterbox.png` 取自 MoonVision 0.2.5 的 `letterbox_7x7_True` 测试用例。示例选取变换前后掩码的类别 `2` 作为前景。[MoonVision 用例](https://github.com/buildliming/moonvision/blob/v0.2.5/verification/extended_augmentation_reference.json)
