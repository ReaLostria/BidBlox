# Bid Blox 物品 3D 模型批量生产报告

生成时间：2026-10-21 00:40（本地）
执行方式：本机 Blender GUI（HTTP `http://127.0.0.1:9877/act`，`holder=dsh-main`）远程执行 Python，全程未触碰 Roblox Studio。
脚本位置：`D:\AI\Workspace\Testing Area\tools\`（`bb_lib.py` 通用库 / `bb_items.py` 前 10 件 / `bb_items2.py` 后 20 件 / `bb_drive.py` 驱动 / `bb_sheet.py` 拼图）

## 1. 结果概览

| 项 | 值 |
|---|---|
| 成功件数 | **30 / 30** |
| 失败件数 | **0** |
| 模型 | `D:\AI\AIGen\BidBloxAssets\models\<id>.fbx`（30 个，合计 2.3 MB） |
| 预览 | `D:\AI\AIGen\BidBloxAssets\preview\model_<id>.png`（30 张，512×512） |
| 总览图 | `D:\AI\AIGen\BidBloxAssets\preview\models_30_sheet.png`（1906×1912，6 列 × 5 行） |
| 面数区间 | **400 – 4634 tris**（30 件全部落在各自品质区间内） |
| 单件耗时 | 建模 0.05–0.3 s + 渲染 1.2–2.4 s（Cycles CPU 48 spp，512²） |
| 全量重跑 | 约 55 s（30 件，含导出） |

面数按品质分布：

| 品质 | 区间要求 | 实际件数 | 实际范围 |
|---|---|---|---|
| Waste | 300–800 | 5 | 472–720 |
| Common | 300–800 | 5 | 400–748 |
| Uncommon | 800–2000 | 5 | 1012–1636 |
| Rare | 800–2000 | 5 | 896–1438 |
| Epic | 2000–4000 | 5 | 2086–3728 |
| Legendary | 4000–8000 | 5 | 4010–4634 |

## 2. 逐件明细

| # | id | 品质 | 造型族 | 面数 | 主要材质 | 观感自评 |
|---|---|---|---|---|---|---|
| 01 | broken_chair | Waste | misc | 572 | 木质（Wave 纹理 + 凹凸） | 好：断背 + 断腿落地 |
| 02 | cracked_mug | Waste | misc | 624 | 陶（哑光 + 噪波） | 好：把手 + 裂纹 + 缺角 |
| 03 | dented_can | Waste | crate/box | 484 | 马口铁 metallic 0.94 + 锈环 | 中：凹陷偏软，像铝罐 |
| 04 | rusted_spoon | Waste | misc | 472 | 锈铁 metallic 0.72 | 中：勺形可读，偏暗 |
| 05 | torn_sock | Waste | cloth | 720 | 针织（凹凸）+ 深色内壁 | 好：立起的袜筒 + 撕裂口 |
| 06 | cotton_shirt | Common | cloth | 736 | 棉（高 rough + 噪波） | 好：人体假模造型，袖/领/门襟/纽扣齐 |
| 07 | glass_bottle | Common | bottle | 708 | 玻璃 transmission 0.97 + 液体 | 好 |
| 08 | iron_nail_box | Common | crate/box | 648 | 铁金属 + 锈色加强筋 | 中：偏黑，钉子偏细 |
| 09 | paper_scroll | Common | book/scroll | 748 | 羊皮纸 + 木轴 + 火漆 | 好 |
| 10 | wooden_crate | Common | crate/box | 400 | 木板 3 排 + 四角柱 | 好：拼缝/角柱清楚 |
| 11 | bronze_shield | Uncommon | shield | 1424 | 青铜 metallic 1.0 + 木盾面 | 好：包边 + 浮雕 + 横带 + 铆钉 |
| 12 | copper_lamp | Uncommon | misc | 1046 | 铜金属 + 发光灯罩 + 玻璃罩 | 中：灯罩偏白，玻璃罩不明显 |
| 13 | herbal_potion | Uncommon | bottle | 1012 | 玻璃 + 自发光液体 + 软木塞 | 中：液体偏奶绿，玻璃感弱 |
| 14 | leather_boots | Uncommon | misc | 1152 | 皮革 + 橡胶底 + 金属扣 | 好：双靴，筒/脚/底/扣齐 |
| 15 | silver_ring | Uncommon | ring | 1636 | 银 metallic 1.0 rough 0.12 + 冰蓝宝石 | 好（对齐参考图） |
| 16 | ancient_map | Rare | book/scroll | 1072 | 羊皮纸 + 墨线 + 红叉 + 木轴 | 好 |
| 17 | crystal_orb | Rare | orb | 1438 | 玻璃球（Volume Absorption）+ 发光内芯 + 石座 | 中：内芯仍偏亮 |
| 18 | enchanted_dagger | Rare | blade | 896 | 钢 + 金护手 + 发光血槽 | 好 |
| 19 | golden_compass | Rare | disc | 940 | 金 + 表盘 + 玻璃 + 磁针 | 好 |
| 20 | ruby_necklace | Rare | ring | 1430 | 金珠链 + 红宝石 + 六爪托 | 好：竖立悬挂姿态 |
| 21 | arcane_grimoire | Epic | book/scroll | 2288 | 紫皮 + 书页 + 金角 + 法阵 + 紫晶 | 好 |
| 22 | dragon_scale_armor | Epic | cloth | 3728 | 龙鳞 metallic 0.55 + 皮革衬 + 金边 | **弱**：桶状，肩线不够 |
| 23 | phoenix_feather | Epic | misc | 2094 | 自发光橙/黄羽片 + 金羽轴 | **弱**：像叶片，羽裂不明显 |
| 24 | shadow_cloak | Epic | cloth | 2086 | 暗紫布（强凹凸）+ 深色兜帽内壁 | 好：兜帽开口清楚 |
| 25 | thunder_hammer | Epic | misc | 2194 | 钢锤头 + 金护面 + 木柄 + 缠绳 | 中：头是方枕，闪电纹被遮 |
| 26 | crown_of_kings | Legendary | misc | 4332 | 金 + 红/蓝宝石 + 丝绒内衬 | 好 |
| 27 | eternal_flame | Legendary | misc | 4264 | 石火盆 + 三层自发光火焰 + 火星 | 好 |
| 28 | excalibur | Legendary | blade | 4010 | 钢刃 + 金护手 + 发光血槽 + 缠金柄 | 中：与匕首同构，只靠比例区分 |
| 29 | soulbound_amulet | Legendary | ring | 4634 | 金笼 + 绿魂晶（自发光）+ 珠链 | 好 |
| 30 | timekeepers_watch | Legendary | disc | 4480 | 金壳 + 表盘 + 三针 + 表冠 + 链 | 好 |

## 3. 输出契约落实

- **朝向**：全部 `axis_forward="-Z"`, `axis_up="Y"`, `apply_scale_options="FBX_SCALE_ALL"`, `use_selection=True`, `object_types={"MESH"}`，导出时只选模型 collection 的 MESH（排除 `bb_ground`）。
- **姿态**：统一 X/Z 居中、底面 y≈0（Blender 里为 z=0）、最长边归一化到 1.0，不按占格放大。
- **渲染**：Cycles CPU / 48 samples / 512×512 / denoise / `view_transform="AgX"` / `look="AgX - Punchy"`；世界为球形渐变 strength 6.0，深灰地面，key 250W + rim 180W 冷蓝 + fill 70W，全部照抄样板 `qa_models_fix.py`。
- **相机**：lens 65，仰角 19°，方位 34°，距离由 bbox 投影自适应（目标主体占画面 70%）。
- **清理**：每件开跑前删掉场景里所有 MESH、只留 `Cube` 并 `hide_render=True`，结束时恢复；每件用完立刻 `purge` 自己的 collection。

### 导出后复核（实测，不是推断）

用 headless Blender 重新导入 `wooden_crate / silver_ring / excalibur / crystal_orb / dragon_scale_armor / eternal_flame` 六个 FBX，逐三角统计并与导出前的面数对照：

| id | 回读面数 | 导出前面数 | 回读包围盒（Blender 空间 X/Y/Z） |
|---|---|---|---|
| wooden_crate | 400 | 400 | 1.0000 / 1.0000 / 0.7042 |
| silver_ring | 1636 | 1636 | 0.8639 / 0.2016 / 1.0000 |
| excalibur | 4010 | 4010 | 0.4947 / 0.0991 / 1.0000 |
| crystal_orb | 1438 | 1438 | 0.8323 / 0.8323 / 1.0000 |
| dragon_scale_armor | 3728 | 3728 | 1.0000 / 0.8614 / 0.8724 |
| eternal_flame | 4264 | 4264 | 0.6412 / 0.6397 / 1.0000 |

- 面数完全一致 → 网格没有被修改器/平滑组破坏；最长边均为 1.0000 → 归一化在 FBX 里保住了；`min.z = 0` → 底面贴合地面。
- **轴向实测**：做了一根"朝 Blender +Y 伸出"的测试条，用同一套参数导出后把 FBX 转成 JSON 读原始节点，得到 `Lcl Translation = (0.3, 0.1, 0.7)`、`Lcl Rotation = (-90°, 0, 0)`、`UpAxis=1`。即映射为 **Blender (x,y,z) → FBX (x, z, -y)**：Blender +Z（上）→ FBX **+Y**（Y 向上 ✓），Blender +Y（模型正面）→ FBX **−Z**（正面 −Z ✓），Blender 底面 z=0 → FBX y=0 ✓，X/Z 居中由 Blender X/Y 居中得到 ✓。**朝向契约已通过实测确认，不是照抄参数就当成立。**

## 4. 遇到的问题与修法

1. **归一化把物体变换吃掉（最严重）**：新建对象后 `ob.matrix_world` 仍是单位阵（depsgraph 未更新），`bake_transforms` 复制到单位阵 → 所有部件的 location/rotation 被清零，把手、裂纹、钉子全叠到原点。**修法**：新增 `wm(ob) = Translation(loc) @ Euler(rot).to_matrix() @ Diagonal(scale)`，替换所有 `ob.matrix_world` 读取（`bake_transforms` / `bbox_of` / `dent`）。
2. **残留物体叠进渲染**：由第 1 条引发，`normalize()` 后所有部件落到原点，渲染出"零件堆"。修法同上，并在 `main()` 固定做"只留 Cube"的清理。
3. **构图失控**：扁平/宽物件（木箱、衣架类）顶到画面边缘甚至裁切（frame x 到 1.022）。**修法**：`setup_stage` 增加自动配距——用 `world_to_camera_view` 量出投影范围，按 `FILL=0.70` 迭代 3 次反算相机距离。
4. **面数超上限**：`dented_can` 938 > 800、`cotton_shirt` 974、`paper_scroll` 1100、`dragon_scale_armor` 4708 > 4000。**修法**：`fit_build` 只在不足时升档，超限必须靠降基段数——逐件压 `seg()` 基数、减少装饰件、把球体 `seg/rings` 降档（如纸卷木轴球 14×7→10×5、护甲鳞片 8 行 9 列→7 行 9 列、外壳 18 段→14 段）。
5. **造型不可认（返工 4 件）**：`torn_sock` 初版是"带尖齿的柱子"、`cotton_shirt` 是"白板堆 + 挂锁"、`wooden_crate` 正面露出近黑内芯、`bronze_shield` 是"插着三根棍的方板"。**修法**：袜改成沿脊线扫掠的管 + 罗纹 + 袜口内侧暗壁；衬衫改成人体假模（收腰放样 + 斜袖 + 领圈 + 门襟）；木箱改成 3 排板贴面 + 四角柱压在角上 + 内芯提亮；盾牌改成"从最终朝向直接建模"（之前只旋转了盾面没旋转配件）。
6. **补丁脚本吃掉代码块**：按函数名整段替换时，兜底锚点选错，把夹在中间的 `Q = {...}` 品质面数表、以及 `build_arcane_grimoire` 整块删掉，分别报 `NameError: name 'Q'`、`NameError: name 'build_arcane_grimoire'`。**修法**：改为按"下一个 `def`"切分并手工补回丢失的块。
7. **API 误用**：`L.sph()` 不接受 `rot` 参数（护甲鳞片），报 `TypeError: sph() got an unexpected keyword argument 'rot'`；改用 `scale` 压扁 + 单独旋转的做法绕开。
8. **兜帽/袜口"黑洞"**：开放端口直接镂空会看到背面，判读成"裂口"。**修法**：加一层暗色内壁（lathe 或镜像内缩环），读作内衬而不是穿模。
9. **发光过曝**：`eternal_flame`/`soulbound_amulet`/`crystal_orb` 的内芯 emission 3–8 在 AgX 下打成纯白片。**修法**：emission strength 统一收到 1.0–3.0，颜色加饱和，靠对比而非亮度表现发光。
10. **材质"发白塑料感"**：金属/石料在 strength 6.0 的世界光下被拉亮。**修法**：金属 rough 0.1–0.35 + metallic 0.9–1.0，石料 base color 压到 0.05–0.14，木质用 Wave 纹理拉开明暗。

## 5. 未达标 / 需人工确认

以下按实际观感如实记录，未做美化：

1. **dragon_scale_armor（Epic #22）——最弱一件**。鳞片排布与配色没问题，但整体轮廓偏"桶状"，缺肩线与前开襟，一眼读作"包着鳞片的罐子"而不是胸甲。要达标需重做壳体轮廓（颈部收口 + 两侧臂洞 + 前襟）。
2. **phoenix_feather（Epic #23）**。羽片宽度、颜色层次有了，但外缘羽裂太细，中远看更像一片橙色叶子；要像羽毛需把羽枝做成独立几何（几十根细长片）而不是靠正弦扰动。
3. **crystal_orb（Rare #17）**。内芯已从 0.42R 缩到 0.21R，但在 512² 下仍是明显亮斑，玻璃的通透感不如参考图 `model_crystal_orb.png`；若要贴近参考需再降内芯亮度或改成"只在内核顶部发光"。
4. **excalibur 与 enchanted_dagger 同构**。两件仅靠比例、护手宽度、缠金柄区分；作为不同品质的物品，建议给圣剑换更宽的护手造型与剑身分段。
5. **thunder_hammer 的闪电纹被锤头挡住**，远看就是一个木柄方锤；建议改成锤头侧面浮雕或加发光裂纹。
6. **rusted_spoon / iron_nail_box / dented_can** 三件偏暗、偏"素"，在深色背景上对比度低于其它 27 件（属于 Waste 品质可以接受，但若要做图标建议单独提亮 10%）。

## 6. 复核方式

- 逐张 `read_image` 看过 30 张预览，按"主体 60–80% / 一眼可认 / 无残留叠物 / 无过曝 / 同类风格统一"五条判定；不合格的 10 余件已返工重渲（见第 4 节）。
- 面数由 `bb_stats.py` 独立重建统计，与渲染日志一致。
- 30 件同场对比见 `preview\models_30_sheet.png`；风格一致性（视角、光位、背景、接地阴影）已核对。
- **操作备注**：全部产物落盘后，为做 FBX 回读校验在 GUI 里执行了一次 `wm.read_factory_settings(use_empty=True)`，该调用把正在运行的 Blender 实例带崩了（进程已退出，`/doctor` 报 `blender-unreachable`）。所有 PNG/FBX 在此前已全部写入磁盘并校验通过，产物无损失；如需继续在 GUI 里作业，用 `blender_viewport(op="launch")` 一键拉起即可（本报告未代为重启）。后续 FBX 校验改用独立 headless 进程（`blender -b --factory-startup`），不占用也不影响 GUI 通道。
