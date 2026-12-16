# Orbix

Orbix 是使用 SwiftUI 开发的 iPhone / iPad qBittorrent 远程客户端，支持 iOS 17.0 及以上。当前版本 **1.2.0（21）**。

## 功能

- 管理多个 qBittorrent 服务器，测试连接、切换、编辑和删除配置。
- 查看任务进度、速度、文件、Tracker 和连接用户；支持暂停、启动、校验、删除及批量操作。
- 添加磁力链接、种子 URL 和 `.torrent` 文件；调用 qBittorrent 搜索插件搜索资源。
- 通过 Radarr 搜索电影和下载资源，选择画质配置与电影目录，由 Radarr 管理下载和完成后的入库。
- 查看传输统计、剩余空间和连接状态。
- 使用自行配置的字幕服务识别语音、翻译字幕并导出 `.srt`。
- Face ID / 设备身份验证应用锁、后台内容遮挡、GitHub Release 更新检查。

## 安装 IPA

编译和 iOS 测试在 **GitHub Actions 的 macOS 运行器**执行，无需在下载服务器安装 Xcode 或编译 App。

1. 打开 [本仓库 Actions](https://github.com/zwthys-cyber/box/actions/workflows/build-ipa.yml)。
2. 选择对应提交的工作流，确认 iOS 回归测试和字幕 API 测试通过。
3. 在 Artifacts 下载任意一个 `Orbix-Unsigned-IPA-macos-*`，解压得到 `Orbix.ipa`。
4. 使用适合自己设备和系统版本的签名、安装方式安装。产物未签名，不能直接点击安装；并非所有 iOS 17+ 设备都支持 TrollStore。

自动构建默认同时运行 `macos-15`（Apple Silicon）、`macos-26`（Apple Silicon）和 `macos-26-intel`（Intel）；手动 Run workflow 可选择 all 或单一路线。不同运行器产出的 App 功能相同，排队时间由 GitHub 决定。XcodeGen 使用官方 2.49.1 通用二进制并校验 SHA-256，不再通过 Homebrew 从源码编译。最终校验要求测试通过且至少有一个可下载的 IPA。

### GitHub 构建缓存

工作流在 GitHub 缓存 XcodeGen 官方二进制、真机构建的 DerivedData，以及模拟器测试的 DerivedData；设备和模拟器缓存分开，构建缓存按运行器架构、Xcode 版本和源码变化区分，工具缓存按固定版本和校验值区分。后续运行可从匹配的缓存恢复编译产物和模块，减少重复工作；IPA 与测试结果不作为缓存复用，仍执行构建及验证。

首次运行需要建立缓存，工具链变化时可能无法命中；缓存不会缩短 GitHub 排队时间，也不保证固定的加速幅度。缓存由 GitHub 管理和淘汰，不保存在下载服务器上。可在仓库 Actions → Caches 查看和删除缓存。新提交使用独立并发组，不会中断正在运行的旧提交；实际并行数量与排队时间由 GitHub 限制。

## 热门电影专区（1.2.0）

底部“热门”标签提供 **近期热门** 与 **热门榜单** 两类海报网格，展示片名、年份、评分和是否已在 Radarr。点击海报进入现有详情，可搜索资源、选择下载或移除电影。

使用 Radarr 自带发现接口提供的 TMDB 数据，沿用设置中的 Radarr 地址和 API Key，无需另行申请 TMDB Key，也不需要在下载服务器部署新服务。仅浏览榜单不会添加电影或启动下载。

- 榜单按 Radarr 返回的趋势/热门标记区分，过滤导入列表中的无关条目与被排除的电影。
- 榜单缓存 15 分钟；切换服务器会清空缓存，可下拉或点击刷新按钮主动更新。
- 海报、评分、片名和简介取决于 Radarr 返回的元数据；信息语言跟随 Radarr 的电影信息语言设置。
- 若 Radarr 无法访问上游电影数据，会显示错误并支持重试，不会伪造榜单或评分。
- 新增和移除电影后，专区会更新相应的入库标记。

## 配置 qBittorrent

先在 qBittorrent 启用 Web UI，再在 App 中添加服务器：

- **主机地址**：IP 或域名，例如 `192.168.1.10`。
- **端口**：Web UI 的实际映射端口，不是 BT 连接端口。
- **用户名、密码**：qBittorrent Web UI 的登录凭据。
- **HTTPS**：与服务器实际访问协议一致。

支持 qBittorrent 4.6+ 和 5.x 的启动、暂停接口差异。测试连接会同时检查登录结果和需要身份验证的版本接口；测试其他服务器不会覆盖当前连接。退出登录保留已保存的服务器列表，但停止自动登录；删除服务器会清除对应的选中配置。

新版会一次性迁移旧版凭据，之后以服务器列表及当前选择为准，避免重启恢复旧服务器。配置和密码存储在设备 Keychain。

## 电影搜索、下载和观看

1. 在 App 的 Radarr 设置中填写服务器、端口、HTTPS 和 API Key。
2. 在 Radarr 网页端先配置根目录、质量配置、索引器和下载客户端，并启用下载完成处理。
3. 搜索电影；新增电影时选择**质量配置、电影目录、是否监控后续画质升级**。已有电影保留其原配置。
4. 搜索资源并选择版本。被 Radarr 拒绝的资源会显示原因；手动继续前应核对片名、年份、画质和做种数，服务端仍可能拒绝抓取。
5. 一次点击会自动完成登记和资源搜索，并显示阶段；首次空结果或短暂网络失败会自动重试一次。登记请求若超时，会查回已登记的电影 ID，不重复添加。
6. App 把抓取请求交给 Radarr，由它选择下载客户端、设置分类并记录下载；完成后按服务端配置导入电影目录。

Emby / Infuse 的媒体库应指向导入后的电影目录，并配置扫描或刷新。Orbix 本身是远程下载管理器，不提供 Emby 播放或异地同步观影功能。若 Radarr 的下载路径映射、权限或完成处理配置错误，App 无法替代服务端修复这些设置。

普通磁力或种子下载仍可直接添加到当前 qBittorrent。新版区分成功、失败和仍在解析的结果；“仍在解析”时先刷新列表确认，不要反复添加同一资源。

### 从 Orbix 移除 Radarr 电影

打开已在 Radarr 中的电影详情，点击“从 Radarr 移除电影”。默认仅移除记录、保留视频；可选择“同时删除视频文件和电影目录”，此时还需再次确认。可选“防止导入列表重新添加”。删除成功后会刷新片库状态。此操作不会自动删除 qBittorrent 种子任务，下载任务需在种子列表中单独处理。

### 下载列表海报

种子列表左侧显示电影海报，替换原来的圆形状态图标；下载状态文字和进度条保留。优先按 Radarr 队列、历史中的下载哈希匹配；旧任务按片名、原名、别名与年份保守匹配，存在歧义时不使用其他电影的海报。无法匹配时显示无图标占位。

需在 App 配置 Radarr，且电影已登记并具备海报元数据。应用内缓存匹配结果和缩略图，元数据请求最多每分钟一次；海报请求失败不会影响任务刷新。

### 删除后及时刷新磁盘空间

App 中删除种子或 Radarr 电影成功后，立即读取当前 qBittorrent 返回的下载磁盘可用空间。删除视频文件时，随后再按 1、2、4 秒间隔复查，统计页继续常规 2 秒刷新，并显示空间更新时间。不再需要退出页面重进。

只移除记录不会腾出空间。若 Radarr 与 qBittorrent 使用硬链接或保留另一份文件，需要删除所有相关占用后才会实际释放空间；数值不会按电影大小推算或伪造增加。此处显示当前 qBittorrent 下载磁盘的空间，不代表另一块媒体盘或服务器全部挂载点。

## 字幕服务

使用仓库内的 [server/subtitle](server/subtitle/README.md)，在 App 设置 → 字幕服务填写地址、端口和 API Key；支持 HTTP 或 HTTPS。

- **服务器视频**：对下载服务器上的文件创建任务，提取音频、Whisper 识别、DeepSeek 翻译，在视频旁生成同名 `.zh.srt`。
- **本地视频**：手机提取音频，上传到自己配置的服务识别，再翻译并导出字幕。
- **字幕 / 文本翻译**：发送到同一个配置的服务，源语言自动识别。

**从旧版升级：**同时更新服务端 `app.py` 并重启服务，新增的 `/api/transcribe`、`/api/translate` 均要求 `X-Api-Key`。App 不再访问写死的第三方字幕 IP。若服务端未更新，原有服务器文件任务仍可使用，本地视频和文本翻译接口会报错。

音频和待翻译文本会离开手机，发送到用户配置的服务器；翻译由该服务器调用 DeepSeek。公网部署可配置 HTTPS 反向代理。默认识别语言为 `auto`；旧环境中的 `LANGUAGE=ja` 需自行改为 `auto` 或指定语言。

## 测试与构建

[工作流](.github/workflows/build-ipa.yml)包括：

- iOS 模拟器单元测试：表单特殊字符、同步增量合并和删除、登录验证、HTTP 错误、新旧下载结果及资源拒绝原因。
- 字幕 API 回归测试：鉴权、返回格式、上传大小限制、失败与成功后的临时文件清理；测试不调用付费 API 或下载 Whisper 模型。
- macOS 上构建未签名 IPA，并检查压缩包完整性和最终产物是否存在。

项目由 [project.yml](project.yml) 和 XcodeGen 生成。iOS 测试和编译需要 Xcode；Linux 上的源码语法检查不能替代 Xcode 类型检查或真机验证。

字幕接口测试可在独立 Python 环境运行：

```bash
pip install fastapi requests httpx uvicorn
python -m unittest discover -s server/subtitle/tests -v
```

## 发布与应用内更新

应用内更新读取 **`zwthys-cyber/box` 的 GitHub Releases**。Actions Artifact 是构建产物，不会自动成为 Release。

确认该版本的测试及 IPA 构建成功后，维护者可创建并推送对应版本标签，例如：

```bash
git tag v1.2.0
git push origin v1.2.0
```

标签工作流在 Intel 路线构建成功后发布带 IPA 的 Release，Apple Silicon 路线保留独立 IPA 构建产物。若该发布任务失败，需在 GitHub 修复或补充 Release 资产。应用内下载得到的仍是未签名 IPA，需要使用兼容的安装方式。

## 项目结构

| 路径 | 内容 |
| --- | --- |
| `ios/Orbix/Models` | 服务器、下载任务、Radarr、字幕及更新模型 |
| `ios/Orbix/Services` | qBittorrent、Radarr、字幕、更新、Keychain 和应用锁 |
| `ios/Orbix/Views`、`Components` | SwiftUI 页面和组件 |
| `ios/Orbix/Utils` | 表单编码、同步快照、字幕解析及格式化 |
| `ios/OrbixTests` | 模型与网络回归测试 |
| `server/subtitle` | 有鉴权的字幕服务及 API 测试 |
| `server/translate_server.py` | 旧独立翻译服务，新版 App 不再连接其写死地址 |
| `docs/1.1.4-fixes.md` | 本次修复与升级说明 |

详见 [1.2.0 升级说明](docs/1.2.0.md)、[1.1.4 修复说明](docs/1.1.4-fixes.md)和[字幕服务部署文档](server/subtitle/README.md)。
