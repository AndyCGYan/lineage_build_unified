# LineageOS 21 Unified Build Scripts

构建脚本集合，用于从 LineageOS 21 源码树中构建：

- **Treble / GSI** —— 通用 `arm64` GSI（vanilla 或带 GApps）
- **Device** —— 指定设备的常规 LineageOS 映像文件
- **Personal** —— 在上面两种模式上叠加个人补丁组

脚本面向无人值守构建：参数化、失败立即中止并给出错误行号，自动保存日志。

---

## 仓库内容

| 文件 | 作用 |
| --- | --- |
| `buildbot_unified.sh` | 主入口。同步源码 → 打补丁 → 构建 → 把产物收集到 `~/build-output` |
| `apply_patches.sh` | 把 `lineage_patches_unified/<group>` 下的补丁应用到对应仓库 |
| `sign_target_files.sh` | 用 `~/.android-certs` 中的私钥对 target-files 包做 release 签名（仅 treble 的 `gN` 目标） |
| `make_clobber.sh` | 清空 `out/`（`make clobber`），用于构建环境损坏时的恢复 |
| `local_manifests_treble/` | treble 模式用的 `repo` local manifest（GSI 设备树、TrebleDroid overlay、GApps 等） |
| `local_manifests_device/` | **需自行创建**，device 模式用的 local manifest |

---

## 快速开始

```bash
mkdir -p lineage-21-build && cd lineage-21-build

# 初始化 LineageOS 21 源码树
repo init -u https://github.com/LineageOS/android.git -b lineage-21.0 --git-lfs --no-clone-bundle

# 克隆构建脚本与补丁仓库（两者都必须放在源码树根目录下）
git clone https://github.com/vamah09/lineageos-21_build_unified  -b lineage-21-light
git clone https://github.com/vamah09/lineageos-21_patches_unified lineage_patches_unified -b lineage-21-light

# 构建 arm64 vanilla + GApps 两个 GSI
bash lineage_build_unified/buildbot_unified.sh treble 64VN 64GN
```

脚本不要求在当前目录，但**必须在源码树内**：如果当前目录没有 `.repo`，脚本会尝试切换到自身所在目录的上一级；仍找不到就直接报错退出。

---

## 用法

```
buildbot_unified.sh <device|treble> <target...> [nosync] [personal] [-y]
```

### Treble / GSI

```bash
buildbot_unified.sh treble 64VN          # arm64 vanilla GSI
buildbot_unified.sh treble 64GN          # arm64 + GApps GSI
buildbot_unified.sh treble 64VN 64GN     # 两者都构建（每个目标都会先 make installclean）
```

| 目标 | lunch combo | 说明 |
| --- | --- | --- |
| `64VN` | `lineage_gsi_arm64_vN-<release>-userdebug` | vanilla，不含 GApps |
| `64GN` | `lineage_gsi_arm64_gN-<release>-userdebug` | 含 GApps（由 `local_manifests_treble/manifest.xml` 里的 `vendor/gapps` 决定） |

GSI 的设备树、TrebleDroid overlay、GApps 等都由 `local_manifests_treble/manifest.xml` 拉取，并且每次构建都会先用它覆盖 `.repo/local_manifests/`。

### Device

```bash
buildbot_unified.sh device <codename> [<codename> ...]
```

device 模式要求存在 `local_manifests_device/` 目录，里面放好目标设备的 local manifest（`device/<vendor>/<codename>`、`vendor/<vendor>`、kernel 等）。目录或 manifest 缺失时会直接报错退出。

⚠️ **device 模式使用 AOSP test-keys，脚本不做 release 签名**（签名流程目前只实现在 GSI 路径上）。需要签名设备包时请走 `target-files-package` + `sign_target_files_apks` + `ota_from_target_files`流程。

### 选项

| 参数 / 变量 | 说明 |
| --- | --- |
| `nosync` | 跳过 `repo sync` 与打补丁，直接用当前源码状态构建（补丁需事先打好） |
| `personal` | 追加 `patches_platform_personal`、`patches_<mode>_personal` 补丁组，产物名加 `-personal`；**同时关闭签名** |
| `-y`, `--yes` | 非交互模式，不等待按键确认（适合 cron / CI） |
| `SYNC_JOBS` | `repo sync` 并发数，默认 `4`（网络/内存受限时上调往往适得其反） |
| `BUILD_LOG` | 设为 `0` 关闭日志文件 |

```bash
# 源码已经同步并打好补丁，只想重新构建
bash lineage_build_unified/buildbot_unified.sh treble 64VN nosync -y
```

---

## 产物

所有产物收集到 `~/build-output/`，并在构建结束时以 `ls -lh` 列出：

```
lineage-21.0-<YYYYMMDD>-UNOFFICIAL-<codename>[-personal].zip        # device
lineage-21.0-<YYYYMMDD>-UNOFFICIAL-<gsi_target>[-personal][-signed].img   # treble
```

- `<YYYYMMDD>` 取 **UTC** 日期（`date -u +%Y%m%d`），与 zip 内部 metadata 的本地日期可能相差一天。
- `-signed` 表示该 GSI 已用 `~/.android-certs` 做了 release 签名。
- 日志写入 `~/build-output/build-<YYYYMMDD>-<HHMMSS>.log`（进程输出同时打印到终端）。

---

## 签名

只有 **treble 且目标为 `*gN`** 时才会签名（vanilla GSI 不签名），流程是：

1. `make target-files-package otatools`
2. `sign_target_files.sh $OUT/signed-target_files.zip` → 内部调用 `sign_target_files_apks`，把 APK 与 APEX payload 都换成 `~/.android-certs` 里的私钥
3. 从签名后的 target-files 中解出 `IMAGES/system.img`，作为最终产物

因此需要 `~/.android-certs/` 下已经生成好 `releasekey`、`platform`、`shared`、`media`、`networkstack`、`sdk_sandbox`、`bluetooth`、`nfc`、`verity` 以及各 APEX 对应的 `.pem` payload key。密钥生成方法见 LineageOS Wiki 的 *Signing builds for release*。

若 `~/.android-certs` 不存在，脚本会提示并**继续构建但不签名**。`personal` 构建一律不签名。

---
脚本设置了 `set -eE` + `ERR` trap：任何一步失败都会立刻中止，并输出 `!! 出错 (line N): <命令>`。

---
### local manifests

每次构建前 `.repo/local_manifests/*.xml` 会被**清空**，再从 `local_manifests_<mode>/` 全量复制。这样做是为了避免切换模式或切换设备时旧 manifest 残留。

### 补丁组

补丁放在另一个仓库 `lineage_patches_unified/` 里，按组分类：

```
lineage_patches_unified/
├── patches_platform/            # 所有构建共用
├── patches_treble/              # treble 专用
├── patches_device/              # device 专用（自行创建）
├── patches_platform_personal/   # personal 覆盖层（自行创建）
└── patches_treble_personal/
```

组内按仓库分目录，目录名用下划线代替 `/`：

```
patches_platform/frameworks_base/0001-Some-fix.patch
patches_platform/build/0001-Another-fix.patch
```

`apply_patches.sh` 的映射规则（目录名 → 源码树路径）：

| 目录名 | 仓库路径 |
| --- | --- |
| `frameworks_base` | `frameworks/base` |
| `build` | `build/make` |
| `frameworks_proto_logging` | `frameworks/proto_logging` |
| `treble_app` | `treble_app` |
| `vendor_hardware_overlay` | `vendor/hardware_overlay` |
| `vendor_partner_gms` | `vendor/partner_gms` |

即：`_` → `/`，去掉前导 `platform/`，再按上表修正特例。新增特例请改 `apply_patches.sh` 里的 `map_project()`。

补丁仓库缺失、或某个补丁组目录不存在时，`buildbot_unified.sh` 会打印警告并跳过该组，不会中断构建。

### 补丁应用行为

`apply_patches.sh <group-dir>` 对每个涉及的仓库：

1. **先重置到 HEAD**：`git am --abort` → `git reset --hard` → `git clean -fdx`
   （被补丁覆盖的仓库里的本地改动会被丢弃，不要在里面保留手工修改）
2. 按文件名顺序（byte 序）逐个应用 `*.patch`；有依赖关系的补丁请用 `0001-`、`0002-` 前缀
3. 首选 `git am -3`（三方合并，保留原始 commit message / 作者）
4. 失败时回退到 `patch -f -p1` + 一次普通 `git commit`；如果留下 `.rej`、或补丁看起来是**反向/已应用**，会立即报错退出并指出具体补丁
5. 任一补丁失败都会让整个构建中止（不会带着半套补丁继续编译）

需要额外的 `repopick` 时，建议放在 `prep_build()` 里（注意只对仍使用原始 remote 的仓库有效）。

---

## 清空构建目录

```bash
bash lineage_build_unified/make_clobber.sh
```

等价于 `lunch lineage_gsi_arm64-<release>-userdebug && make clobber`。
当构建产物异常、`out/` 状态异常、或升级了编译工具链之后使用它。

---

## 说明与限制

- **补丁会重置仓库**：`apply_patches.sh` 对涉及的每个仓库执行 `reset --hard` + `clean -fdx`，任何未提交改动都会丢失。
- **device 构建不签名**，产物为 test-keys；release 签名目前只覆盖 `*gN` GSI。
- **`personal` 会关闭签名**（当前行为，与产物名后缀一致）。
- 产物文件名使用 **UTC** 日期。
- `treble` 模式的每个目标都会执行 `make installclean`，多目标连续构建会明显更慢，但能避免上一目标残留影响下一个。
- 这些脚本是个人用途的构建工具，不产出任何官方 LineageOS 构建。

---
## 参考并使用了下列及其他项目

- LineageOS 21 编译环境搭建 / 签名密钥生成：<https://wiki.lineageos.org/>
- GSI 构建脚本与补丁组：AndyCGYan 的 `https://github.com/AndyCGYan/lineage_build_unified`
`https://github.com/AndyCGYan/lineage_patches_unified`
- TrebleDroid overlay：`TrebleDroid/vendor_hardware_overlay`
- ……
